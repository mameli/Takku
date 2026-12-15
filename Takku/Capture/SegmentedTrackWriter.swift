import Accelerate
import AVFoundation
import TakkuCore

/// Receives the buffers of an audio source with the host time of their first frame.
typealias AudioBufferHandler = @Sendable (AVAudioPCMBuffer, UInt64) -> Void

/// Called from the audio thread when a Segment is complete on disk, with the Recording folder.
typealias SegmentClosedHandler = @Sendable (Segment, URL) -> Void

/// Called once per Track on the first write error, outside the writer lock.
typealias TrackWriteFailureHandler = @Sendable (Track, Error) -> Void

/// Converts the audio of a Track to mono 16 kHz and writes it in AAC Segments.
///
/// `write` is called from the source's real-time audio thread and only copies the incoming PCM
/// buffer onto a bounded serial writer queue, keeping format conversion, AAC compression, file
/// rotation, and JSON manifest writes off the capture callback. `finish` drains queued buffers
/// cleanly on the writer queue so the trailing audio is never lost.
final class SegmentedTrackWriter: @unchecked Sendable {
    /// The Segments written and, if there was one, the error that interrupted the Track.
    struct Outcome {
        let segments: [Segment]
        let error: Error?
    }

    /// Bounded queue headroom (~5.4 s at 21.3 ms/buffer) to prevent unbounded memory growth under I/O stall.
    private static let maxPendingBuffers = 256

    private static var fileSettings: [String: Any] {
        [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Recording.sampleRate, AVNumberOfChannelsKey: 1]
    }

    private let track: Track
    private let directory: URL
    private let meetingStartHostTime: UInt64
    private let segmentDuration: TimeInterval
    private let onSegmentClosed: SegmentClosedHandler
    private let onWriteFailure: TrackWriteFailureHandler?
    private let writerQueue: DispatchQueue
    private let outputFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: Recording.sampleRate, channels: 1, interleaved: false
    )!
    private let lock = NSLock()
    private var converter: AVAudioConverter?
    private var segmenter: TrackSegmenter?
    private var file: AVAudioFile?
    private var fileIndex: Int?
    private var firstError: Error?
    private var isFinished = false
    private var pendingBuffers = 0
    private var lastSound: TimeInterval?

    /// `onSegmentClosed` fires at every Segment change; the last Segment closes with `finish`.
    init(
        track: Track,
        directory: URL,
        meetingStartHostTime: UInt64,
        segmentDuration: TimeInterval,
        onSegmentClosed: @escaping SegmentClosedHandler,
        onWriteFailure: TrackWriteFailureHandler? = nil
    ) {
        self.track = track
        self.directory = directory
        self.meetingStartHostTime = meetingStartHostTime
        self.segmentDuration = segmentDuration
        self.onSegmentClosed = onSegmentClosed
        self.onWriteFailure = onWriteFailure
        self.writerQueue = DispatchQueue(label: "app.takku.track-writer.\(track.rawValue)", qos: .userInitiated)
    }

    /// Segment list updated at every opening: if the app crashes before the stop,
    /// the offsets stay on disk.
    var segmentsFileURL: URL {
        directory.appending(path: Segment.listFileName(for: track))
    }

    func write(_ buffer: AVAudioPCMBuffer, hostTime: UInt64) {
        let decision: (accepted: Bool, saturationError: Error?) = lock.withLock {
            guard !isFinished, firstError == nil else { return (false, nil) }
            guard pendingBuffers < Self.maxPendingBuffers else {
                let error = NSError(
                    domain: "app.takku.track-writer",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Audio writer queue saturated (disk I/O too slow)."]
                )
                firstError = error
                return (false, error)
            }
            pendingBuffers += 1
            return (true, nil)
        }
        if let saturationError = decision.saturationError {
            onWriteFailure?(track, saturationError)
            return
        }
        guard decision.accepted, let copied = Self.copyBuffer(buffer) else {
            if decision.accepted {
                lock.withLock { pendingBuffers = max(0, pendingBuffers - 1) }
            }
            return
        }
        nonisolated(unsafe) let queuedBuffer = copied
        writerQueue.async { [self] in
            let reportedError: Error? = lock.withLock {
                defer { pendingBuffers = max(0, pendingBuffers - 1) }
                guard firstError == nil else { return nil }
                do {
                    try writeLocked(queuedBuffer, hostTime: hostTime)
                    return nil
                } catch {
                    firstError = error
                    return error
                }
            }
            if let reportedError {
                onWriteFailure?(track, reportedError)
            }
        }
    }

    /// Deep-copies an audio callback buffer so the capture thread can reuse its memory immediately.
    private static func copyBuffer(_ source: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard source.frameLength > 0,
              let copy = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: source.frameLength)
        else { return nil }
        copy.frameLength = source.frameLength
        let srcList = UnsafeMutableAudioBufferListPointer(source.mutableAudioBufferList)
        let dstList = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for i in 0..<min(srcList.count, dstList.count) {
            guard let srcData = srcList[i].mData, let dstData = dstList[i].mData else { continue }
            let byteCount = Int(min(srcList[i].mDataByteSize, dstList[i].mDataByteSize))
            memcpy(dstData, srcData, byteCount)
            dstList[i].mDataByteSize = UInt32(byteCount)
        }
        return copy
    }

    /// When the Track last received sound, in seconds from the start of the Meeting; `nil` if never.
    /// The silence written to fill holes does not count.
    var lastSoundTime: TimeInterval? {
        lock.withLock { lastSound }
    }

    func finish() -> Outcome {
        lock.withLock { isFinished = true }
        // Drain every buffer queued before Stop so the trailing tail is never lost.
        writerQueue.sync {}
        return lock.withLock {
            file?.close()
            file = nil
            let validSegments = (segmenter?.segments ?? []).filter { segment in
                let path = directory.appending(path: segment.fileName).path(percentEncoded: false)
                return FileManager.default.fileExists(atPath: path)
            }
            return Outcome(segments: validSegments, error: firstError)
        }
    }

    private func writeLocked(_ buffer: AVAudioPCMBuffer, hostTime: UInt64) throws {
        let converted = try convert(buffer)
        guard converted.frameLength > 0 else { return }

        let start = secondsSinceMeetingStart(hostTime)
        if Self.peak(of: converted) > TrackSilence.soundThreshold {
            lastSound = start + Double(converted.frameLength) / Recording.sampleRate
        }
        if let segmenter {
            try appendSilence(frames: segmenter.silenceFrames(beforeBufferAt: start))
        } else {
            segmenter = TrackSegmenter(
                track: track,
                sampleRate: Recording.sampleRate,
                trackStart: start,
                segmentDuration: segmentDuration
            )
        }
        try append(converted)
    }

    /// Fills a hole in the audio (the source stopped for a while) in blocks of at most 10 seconds.
    private func appendSilence(frames: Int) throws {
        var remaining = frames
        while remaining > 0 {
            let count = AVAudioFrameCount(min(remaining, Int(10 * Recording.sampleRate)))
            let silence = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: count)!
            silence.frameLength = count
            silence.floatChannelData![0].update(repeating: 0, count: Int(count))
            try append(silence)
            remaining -= Int(count)
        }
    }

    private func append(_ converted: AVAudioPCMBuffer) throws {
        let previous = segmenter!.segments.last
        let segment = segmenter!.place(frameCount: Int(converted.frameLength))
        if segment.index != fileIndex {
            if let file, let previous {
                file.close()
                onSegmentClosed(previous, directory)
            }
            file = try AVAudioFile(
                forWriting: directory.appending(path: segment.fileName),
                settings: Self.fileSettings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            fileIndex = segment.index
            try JSONEncoder().encode(segmenter!.segments).write(to: segmentsFileURL, options: .atomic)
        }
        try file!.write(from: converted)
    }

    private func convert(_ buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        if converter?.inputFormat != buffer.format {
            guard let newConverter = AVAudioConverter(from: buffer.format, to: outputFormat) else {
                throw CaptureError.unsupportedFormat(buffer.format.description)
            }
            if buffer.format.channelCount > 2 {
                // Multichannel input (audio interfaces, Recordings made with voice processing
                // up to 1.5.1, whose channel 0 is the one cleaned of echo): the first channel.
                newConverter.channelMap = [0]
            } else {
                newConverter.downmix = true
            }
            converter = newConverter
        }

        let ratio = outputFormat.sampleRate / buffer.format.sampleRate
        let frames = (Double(buffer.frameLength) * ratio).rounded(.up)
        guard frames.isFinite, frames < Double(UInt32.max) - 1 else {
            throw CaptureError.unsupportedFormat(buffer.format.description)
        }
        let capacity = AVAudioFrameCount(frames) + 1
        let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity)!

        var consumed = false
        var conversionError: NSError?
        let status = converter!.convert(to: output, error: &conversionError) { _, inputStatus in
            if consumed {
                inputStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        if status == .error, let conversionError { throw conversionError }
        return output
    }

    private static func peak(of buffer: AVAudioPCMBuffer) -> Float {
        var peak: Float = 0
        vDSP_maxmgv(buffer.floatChannelData![0], 1, &peak, vDSP_Length(buffer.frameLength))
        return peak
    }

    private func secondsSinceMeetingStart(_ hostTime: UInt64) -> TimeInterval {
        guard hostTime > meetingStartHostTime else { return 0 }
        return AVAudioTime.seconds(forHostTime: hostTime - meetingStartHostTime)
    }
}
