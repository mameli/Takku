import Foundation

/// Real setup readiness summary for the onboarding final screen and Settings,
/// distinguishing ready, missing required items, and optional items without ever claiming
/// "All set" when a required prerequisite is missing.
public struct SetupReadiness: Equatable, Sendable {
    public enum ItemState: Equatable, Sendable {
        case ready
        case inProgress(String)
        case missing(String)
        case optionalOff(String)
    }

    public struct Item: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let detail: String
        public let isRequired: Bool
        public let state: ItemState

        public init(id: String, title: String, detail: String, isRequired: Bool, state: ItemState) {
            self.id = id
            self.title = title
            self.detail = detail
            self.isRequired = isRequired
            self.state = state
        }
    }

    public let items: [Item]

    public var isReadyToRecord: Bool {
        items.filter(\.isRequired).allSatisfy { item in
            if case .ready = item.state { return true }
            return false
        }
    }

    public var missingRequiredCount: Int {
        items.filter { item in
            guard item.isRequired else { return false }
            if case .ready = item.state { return false }
            return true
        }.count
    }

    public var headline: String {
        isReadyToRecord ? "All set" : "Almost ready"
    }

    public static func evaluate(
        microphoneAuthorized: Bool,
        systemAudioReady: Bool?,
        vaultConfigured: Bool,
        transcriptionModelReady: Bool,
        transcriptionModelProgress: String?,
        transcriptionModelError: String?,
        summaryProfileName: String?,
        notificationsAuthorized: Bool,
        screenRecordingAuthorized: Bool
    ) -> SetupReadiness {
        var items: [Item] = []

        items.append(Item(
            id: "microphone",
            title: "Microphone",
            detail: microphoneAuthorized ? "Allowed" : "Required to record your voice",
            isRequired: true,
            state: microphoneAuthorized ? .ready : .missing("Open System Settings → Microphone")
        ))

        let sysState: ItemState
        let sysDetail: String
        switch systemAudioReady {
        case true:
            sysState = .ready
            sysDetail = "Allowed"
        case false:
            sysState = .missing("Allow Screen & System Audio Recording")
            sysDetail = "Not allowed yet"
        case nil:
            sysState = .optionalOff("macOS will ask at your first meeting")
            sysDetail = "Not tested yet"
        }
        items.append(Item(
            id: "systemAudio",
            title: "System audio",
            detail: sysDetail,
            isRequired: false,
            state: sysState
        ))

        items.append(Item(
            id: "vault",
            title: "Notes folder",
            detail: vaultConfigured ? "Configured" : "Required to save notes and Transcripts",
            isRequired: true,
            state: vaultConfigured ? .ready : .missing("Choose a notes folder")
        ))

        let modelState: ItemState
        let modelDetail: String
        if transcriptionModelReady {
            modelState = .ready
            modelDetail = "Downloaded and ready"
        } else if let error = transcriptionModelError {
            modelState = .missing(error)
            modelDetail = "Download failed"
        } else if let progress = transcriptionModelProgress {
            modelState = .inProgress(progress)
            modelDetail = progress
        } else {
            modelState = .missing("Model not downloaded yet")
            modelDetail = "Download required before first transcription"
        }
        items.append(Item(
            id: "model",
            title: "Transcription model",
            detail: modelDetail,
            isRequired: true,
            state: modelState
        ))

        items.append(Item(
            id: "summary",
            title: "Summary",
            detail: summaryProfileName ?? "Transcript only (no Summary Provider selected)",
            isRequired: false,
            state: summaryProfileName != nil ? .ready : .optionalOff("Optional: add a Summary Profile anytime")
        ))

        items.append(Item(
            id: "notifications",
            title: "Notifications (optional)",
            detail: notificationsAuthorized ? "Allowed" : "Off — you may miss recording warnings",
            isRequired: false,
            state: notificationsAuthorized ? .ready : .optionalOff("Enable in System Settings → Notifications")
        ))

        items.append(Item(
            id: "screenshots",
            title: "Screenshots (optional)",
            detail: screenRecordingAuthorized ? "Allowed" : "Optional — Marks still work without it",
            isRequired: false,
            state: screenRecordingAuthorized ? .ready : .optionalOff("Enable Screen Recording when needed")
        ))

        return SetupReadiness(items: items)
    }
}
