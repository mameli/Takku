import Foundation

/// Tracks write failures per audio Track during a single Meeting, so the first failure is surfaced
/// immediately without repeating on every audio buffer and never leaks into the next Meeting.
public struct TrackWriteHealth: Equatable, Sendable {
    public struct Failure: Equatable, Sendable {
        public let track: Track
        public let reason: String
        public let remedy: String

        public init(track: Track, reason: String, remedy: String) {
            self.track = track
            self.reason = reason
            self.remedy = remedy
        }
    }

    private var failuresByTrack: [Track: Failure] = [:]

    public init() {}

    /// Records a write failure for `track`. Returns the new `Failure` only on the first error
    /// for that Track; subsequent buffers return `nil`.
    @discardableResult
    public mutating func recordFailure(track: Track, reason: String) -> Failure? {
        guard failuresByTrack[track] == nil else { return nil }
        let failure = Failure(track: track, reason: reason, remedy: Self.remedy(for: track, reason: reason))
        failuresByTrack[track] = failure
        return failure
    }

    public mutating func reset() {
        failuresByTrack.removeAll()
    }

    public func failure(for track: Track) -> Failure? {
        failuresByTrack[track]
    }

    public func hasFailure(for track: Track) -> Bool {
        failuresByTrack[track] != nil
    }

    public var isEmpty: Bool {
        failuresByTrack.isEmpty
    }

    public var orderedFailures: [Failure] {
        Track.allCases.compactMap { failuresByTrack[$0] }
    }

    public static func remedy(for track: Track, reason: String) -> String {
        let lower = reason.lowercased()
        let otherTrack = track == .me ? "Others" : "Me"
        if lower.contains("space") || lower.contains("disk full") || lower.contains("enospc") {
            return "Free disk space and stop the meeting to keep the valid segments."
        }
        return "\(otherTrack) is still recording. Check free disk space or audio input, then stop to keep the valid segments."
    }
}
