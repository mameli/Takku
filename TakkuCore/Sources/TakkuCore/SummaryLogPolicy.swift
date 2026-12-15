import Foundation

/// Policy for the Summary log: opt-in on fresh installs (ADR 0018), preserving existing installs'
/// explicit or implicit preferences, and supporting bounded temporary activation that survives restarts.
public struct SummaryLogPolicy: Equatable, Sendable {
    public var permanentEnabled: Bool
    public var temporaryUntil: Date?
    public var previousChoice: Bool?

    public init(permanentEnabled: Bool, temporaryUntil: Date? = nil, previousChoice: Bool? = nil) {
        self.permanentEnabled = permanentEnabled
        self.temporaryUntil = temporaryUntil
        self.previousChoice = previousChoice
    }

    /// Resolves the initial `permanentEnabled` value for an installation:
    /// - Explicit saved preference always wins.
    /// - Existing installation upgrading without an explicit key preserves the prior implicit `true` (ADR 0010).
    /// - Fresh installation starts with `false` (ADR 0018).
    public static func resolvedDefault(
        explicitPreference: Bool?,
        isExistingInstallation: Bool
    ) -> Bool {
        if let explicitPreference { return explicitPreference }
        return isExistingInstallation
    }

    /// Whether logging should write entries at `now`.
    public func isEnabled(at now: Date = Date()) -> Bool {
        if let temporaryUntil, now < temporaryUntil {
            return true
        }
        return permanentEnabled
    }

    /// Whether a temporary window is currently active at `now`.
    public func isTemporarilyActive(at now: Date = Date()) -> Bool {
        guard let temporaryUntil else { return false }
        return now < temporaryUntil
    }

    /// Activates temporary logging until `now + duration`, remembering the previous choice.
    public mutating func enableTemporarily(for duration: TimeInterval = 24 * 3600, now: Date = Date()) {
        if previousChoice == nil {
            previousChoice = permanentEnabled
        }
        temporaryUntil = now.addingTimeInterval(duration)
    }

    /// Ends temporary activation early and restores the previous choice without deleting log files.
    public mutating func cancelTemporary() {
        if let prev = previousChoice {
            permanentEnabled = prev
        }
        temporaryUntil = nil
        previousChoice = nil
    }

    /// Reconciles expired temporary windows so state returns cleanly to `previousChoice`.
    public mutating func reconcile(at now: Date = Date()) {
        if let temporaryUntil, now >= temporaryUntil {
            if let prev = previousChoice {
                permanentEnabled = prev
            }
            self.temporaryUntil = nil
            self.previousChoice = nil
        }
    }
}
