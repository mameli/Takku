#!/usr/bin/env swift
import Accelerate
import AVFoundation
import Foundation

// Reproducible audio callback benchmark (Tickets 21 & 22):
// Measures time spent on the capture callback thread for 48kHz stereo -> 16kHz mono AAC
// across 1,500 buffers (~32s) with 6 Segment rotations, comparing direct I/O vs serial queue offload.

let tempDir = FileManager.default.temporaryDirectory
    .appending(path: "takku-audio-bench-\(UUID().uuidString)", directoryHint: .isDirectory)
try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempDir) }

let inputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false)!
let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000.0, AVNumberOfChannelsKey: 1]

let inputFrames: AVAudioFrameCount = 1024 // 21.333 ms buffer period at 48 kHz
let inputBuffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: inputFrames)!
inputBuffer.frameLength = inputFrames
for ch in 0..<2 {
    for i in 0..<Int(inputFrames) {
        inputBuffer.floatChannelData![ch][i] = sin(Float(i) * 0.05) * 0.3
    }
}

func stats(_ arr: [Double]) -> String {
    let s = arr.sorted()
    let p50 = s[s.count / 2]
    let p95 = s[Int(Double(s.count - 1) * 0.95)]
    let p99 = s[Int(Double(s.count - 1) * 0.99)]
    let mx = s.last ?? 0
    return String(format: "n=%d p50=%.3fms p95=%.3fms p99=%.3fms max=%.3fms", s.count, p50, p95, p99, mx)
}

func runBenchmark(offloaded: Bool) throws {
    let converter = AVAudioConverter(from: inputFormat, to: outputFormat)!
    converter.downmix = true
    let queue = DispatchQueue(label: "bench.writer", qos: .userInitiated)
    var normalMs: [Double] = []
    var rotationMs: [Double] = []
    var file: AVAudioFile?
    let totalBuffers = 1500
    let rotateEvery = 250

    func processBuffer(_ buffer: AVAudioPCMBuffer, idx: Int, isRotation: Bool) throws {
        let outCap = AVAudioFrameCount((Double(buffer.frameLength) * (16_000.0 / 48_000.0)).rounded(.up)) + 1
        let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: outCap)!
        var consumed = false
        var err: NSError?
        _ = converter.convert(to: output, error: &err) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true; status.pointee = .haveData; return buffer
        }
        var peak: Float = 0
        vDSP_maxmgv(output.floatChannelData![0], 1, &peak, vDSP_Length(output.frameLength))
        if isRotation {
            file?.close()
            let segURL = tempDir.appending(path: "\(offloaded ? "off" : "dir")-\(idx / rotateEvery).m4a")
            file = try AVAudioFile(forWriting: segURL, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            let manifest = Array(0...(idx / rotateEvery)).map { "me-\($0).m4a" }
            try JSONEncoder().encode(manifest).write(to: tempDir.appending(path: "me-segments.json"), options: .atomic)
        }
        try file!.write(from: output)
    }

    for idx in 0..<totalBuffers {
        let start = DispatchTime.now().uptimeNanoseconds
        let isRotation = (idx % rotateEvery == 0)

        if offloaded {
            let copy = AVAudioPCMBuffer(pcmFormat: inputBuffer.format, frameCapacity: inputBuffer.frameLength)!
            copy.frameLength = inputBuffer.frameLength
            for ch in 0..<Int(inputBuffer.format.channelCount) {
                memcpy(copy.floatChannelData![ch], inputBuffer.floatChannelData![ch], Int(inputBuffer.frameLength) * MemoryLayout<Float>.size)
            }
            queue.async {
                try? processBuffer(copy, idx: idx, isRotation: isRotation)
            }
        } else {
            try processBuffer(inputBuffer, idx: idx, isRotation: isRotation)
        }

        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
        if isRotation { rotationMs.append(elapsedMs) } else { normalMs.append(elapsedMs) }
    }
    if offloaded { queue.sync {} }
    file?.close()

    print(offloaded ? "=== Offloaded to serial writer queue ===" : "=== Direct on audio callback ===")
    print("  Normal:   " + stats(normalMs))
    print("  Rotation: " + stats(rotationMs))
}

print("Buffer period: 21.333ms (1024 frames @ 48kHz stereo -> 16kHz mono AAC)")
try runBenchmark(offloaded: false)
try runBenchmark(offloaded: true)
