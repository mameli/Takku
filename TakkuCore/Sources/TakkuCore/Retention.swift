import Foundation

/// How long the audio of a Meeting is kept, 7 days unless the user chooses otherwise, forever
/// included. The Transcript stays in the Vault forever.
public enum Retention {
    public static let days = 7

    public enum FailedPhase: String, Codable, Equatable, Sendable {
        /// No Transcript is available yet: deleting the audio loses the only source.
        case transcription
        /// The Transcript is saved, only the Summary failed: Regeneration still works after audio expires.
        case summary
    }

    public struct Item: Sendable {
        public let takkuID: UUID
        public let startedAt: Date
        public let status: ProcessingRecord.Status
        public let isKept: Bool

        public init(takkuID: UUID, startedAt: Date, status: ProcessingRecord.Status, isKept: Bool = false) {
            self.takkuID = takkuID
            self.startedAt = startedAt
            self.status = status
            self.isKept = isKept
        }
    }

    public struct FailedCandidate: Sendable {
        public let takkuID: UUID
        public let retainedSince: Date
        public let status: ProcessingRecord.Status
        public let hasAudio: Bool
        public let hasTranscript: Bool
        public let isKept: Bool

        public init(
            takkuID: UUID,
            retainedSince: Date,
            status: ProcessingRecord.Status,
            hasAudio: Bool,
            hasTranscript: Bool,
            isKept: Bool = false
        ) {
            self.takkuID = takkuID
            self.retainedSince = retainedSince
            self.status = status
            self.hasAudio = hasAudio
            self.hasTranscript = hasTranscript
            self.isKept = isKept
        }
    }

    public struct ExpiryWarning: Equatable, Sendable, Identifiable {
        public let takkuID: UUID
        public let expiresAt: Date
        public let failedPhase: FailedPhase
        public let reason: String
        public let hasAudio: Bool
        public let hasTranscript: Bool

        public var id: UUID { takkuID }
        public var canReprocess: Bool { hasAudio }
        public var canRegenerate: Bool { hasTranscript }

        public init(
            takkuID: UUID,
            expiresAt: Date,
            failedPhase: FailedPhase,
            reason: String,
            hasAudio: Bool,
            hasTranscript: Bool
        ) {
            self.takkuID = takkuID
            self.expiresAt = expiresAt
            self.failedPhase = failedPhase
            self.reason = reason
            self.hasAudio = hasAudio
            self.hasTranscript = hasTranscript
        }
    }

    /// When a Recording retained since `retainedSince` expires; `nil` when audio is kept forever.
    public static func expiryDate(retainedSince: Date, days: Int?) -> Date? {
        guard let days else { return nil }
        return retainedSince.addingTimeInterval(Double(days) * 86_400)
    }

    /// Whether a Recording is already past its automatic expiry date.
    public static func isExpired(retainedSince: Date, now: Date, days: Int?) -> Bool {
        guard let expiry = expiryDate(retainedSince: retainedSince, days: days) else { return false }
        return expiry <= now
    }

    /// Recordings to delete: older than `days` days, already concluded (processed or failed),
    /// and not explicitly kept. Those still pending are kept. `nil` days: the audio is kept forever.
    public static func expired(_ items: [Item], now: Date, days: Int? = days) -> [UUID] {
        guard let days else { return [] }
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        return items
            .filter { !$0.isKept && $0.startedAt < limit && !$0.status.isPending }
            .map(\.takkuID)
    }

    /// Failed Recordings approaching expiration, without extending their expiry date.
    /// Returns both all currently at-risk Recordings (for menu/Settings) and the subset not yet
    /// notified (`warnedIDs`), preventing duplicate notifications.
    public static func expiringFailed(
        _ candidates: [FailedCandidate],
        now: Date,
        days: Int? = days,
        warnedIDs: Set<UUID> = []
    ) -> (allAtRisk: [ExpiryWarning], newlyWarned: [ExpiryWarning]) {
        guard let days, days > 0 else { return ([], []) }
        let leadSeconds: TimeInterval = days <= 2 ? 86_400 : 2 * 86_400
        let allAtRisk: [ExpiryWarning] = candidates.compactMap { candidate in
            guard !candidate.isKept,
                  candidate.hasAudio,
                  case .failed(let reason) = candidate.status,
                  let expiresAt = expiryDate(retainedSince: candidate.retainedSince, days: days),
                  expiresAt > now,
                  expiresAt.timeIntervalSince(now) <= leadSeconds
            else { return nil }
            let phase: FailedPhase = candidate.hasTranscript ? .summary : .transcription
            return ExpiryWarning(
                takkuID: candidate.takkuID,
                expiresAt: expiresAt,
                failedPhase: phase,
                reason: reason,
                hasAudio: candidate.hasAudio,
                hasTranscript: candidate.hasTranscript
            )
        }
        .sorted { $0.expiresAt < $1.expiresAt }

        let newlyWarned = allAtRisk.filter { !warnedIDs.contains($0.takkuID) }
        return (allAtRisk, newlyWarned)
    }
}
