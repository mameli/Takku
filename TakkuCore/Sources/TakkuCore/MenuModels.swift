import Foundation

/// Capabilities of a Meeting in the menu, computed from real state so impossible actions are never offered.
public struct MeetingCapabilities: Equatable, Sendable {
    public let status: ProcessingRecord.Status
    public let hasVault: Bool
    public let hasNote: Bool
    public let hasTranscript: Bool
    public let hasRecording: Bool
    public let hasUsableProfile: Bool

    public init(
        status: ProcessingRecord.Status,
        hasVault: Bool,
        hasNote: Bool,
        hasTranscript: Bool,
        hasRecording: Bool,
        hasUsableProfile: Bool
    ) {
        self.status = status
        self.hasVault = hasVault
        self.hasNote = hasNote
        self.hasTranscript = hasTranscript
        self.hasRecording = hasRecording
        self.hasUsableProfile = hasUsableProfile
    }

    public var canOpenNote: Bool { hasNote }
    public var canOpenTranscript: Bool { hasTranscript }
    public var canNameSpeakers: Bool { status.canRetry && hasVault && hasTranscript }
    public var canShowRegenerate: Bool { status.canRetry && hasVault && hasTranscript }
    public var canRegenerate: Bool { canShowRegenerate && hasUsableProfile }
    public var canReprocess: Bool { status.canRetry && hasRecording }
    public var canKeepAudio: Bool { hasRecording }
    public var canStopProcessing: Bool { status.isPending && status != .recording }
}

/// Live audio state of one Track during a Meeting, distinguishing waiting, active sound,
/// silence, and a write failure without ever confusing silence with a failure.
public enum LiveTrackStatus: Equatable, Sendable {
    case waiting
    case active
    case quiet
    case silent(minutes: Int)
    case failed(reason: String)

    /// Evaluates the live status of a Track at `elapsed` seconds since the start of the Meeting.
    /// - Parameters:
    ///   - lastSound: Seconds from Meeting start when sound was last detected, or `nil` if never.
    ///   - elapsed: Seconds elapsed since Meeting start.
    ///   - writeFailure: First write failure on this Track, if any.
    ///   - recentWindow: Seconds within which sound counts as actively receiving audio.
    public static func evaluate(
        lastSound: TimeInterval?,
        elapsed: TimeInterval,
        writeFailure: TrackWriteHealth.Failure?,
        recentWindow: TimeInterval = 15
    ) -> LiveTrackStatus {
        if let writeFailure {
            return .failed(reason: writeFailure.reason)
        }
        if let silentMinutes = TrackSilence.silentMinutes(lastSound: lastSound, now: elapsed) {
            return .silent(minutes: silentMinutes)
        }
        guard let lastSound else {
            return .waiting
        }
        if elapsed - lastSound <= recentWindow {
            return .active
        }
        return .quiet
    }

    public func label(for track: Track) -> String {
        let name = track == .me ? "Microphone" : "System audio"
        switch self {
        case .waiting:
            return "\(name): waiting for audio…"
        case .active:
            return "\(name): receiving audio"
        case .quiet:
            return "\(name): ready (quiet)"
        case .silent(let minutes):
            return "\(name): silent for \(minutes) min"
        case .failed(let reason):
            return "\(name): stopped saving (\(reason))"
        }
    }

    public func symbolName(for track: Track) -> String {
        switch self {
        case .waiting:
            return "waveform"
        case .active:
            return track == .me ? "mic.fill" : "speaker.wave.2.fill"
        case .quiet:
            return track == .me ? "mic" : "speaker.wave.1"
        case .silent:
            return track == .me ? "mic.slash" : "speaker.slash"
        case .failed:
            return "exclamationmark.triangle.fill"
        }
    }
}

/// Structured, user-actionable error details shown in the Error Details window instead of a
/// truncated tooltip. Technical details are sanitized so credentials never leak when copied.
public struct ActionableError: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let title: String
    public let fullMessage: String
    public let whatIsSaved: String
    public let remedy: String
    public let technicalDetails: String
    public let meetingID: UUID?
    public let canRetry: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        fullMessage: String,
        whatIsSaved: String,
        remedy: String,
        technicalDetails: String? = nil,
        meetingID: UUID? = nil,
        canRetry: Bool = false
    ) {
        self.id = id
        self.title = title
        self.fullMessage = fullMessage
        self.whatIsSaved = whatIsSaved
        self.remedy = remedy
        self.technicalDetails = Self.sanitize(technicalDetails ?? fullMessage)
        self.meetingID = meetingID
        self.canRetry = canRetry
    }

    /// Short one-line label for menu items.
    public var menuSummary: String {
        let oneLine = fullMessage.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        guard oneLine.count > 44 else { return oneLine }
        return oneLine.prefix(44).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Copyable diagnostic text without credentials or Meeting content.
    public var copyableReport: String {
        """
        \(title)
        Cause: \(Self.sanitize(fullMessage))
        Saved: \(whatIsSaved)
        Next step: \(remedy)
        Details: \(technicalDetails)
        """
    }

    /// Removes bearer tokens, common API keys, and credentials in URLs.
    public static func sanitize(_ text: String) -> String {
        var result = text
        // Redact Bearer tokens
        result = result.replacingOccurrences(
            of: #"(?i)Bearer\s+[A-Za-z0-9._\-]+"#,
            with: "Bearer [REDACTED]",
            options: .regularExpression
        )
        // Redact common API key prefixes (sk-..., key-..., ghp_...)
        result = result.replacingOccurrences(
            of: #"\b(?:sk|pk|rk|ghp|gho|xoxb|xoxp)-[A-Za-z0-9_\-]{8,}\b"#,
            with: "[REDACTED_KEY]",
            options: .regularExpression
        )
        // Redact credentials embedded in URLs (https://user:pass@host)
        result = result.replacingOccurrences(
            of: #"(https?://)[^/\s@]+@"#,
            with: "$1[REDACTED]@",
            options: .regularExpression
        )
        return result
    }
}
