import Foundation
import Testing
@testable import TakkuCore

@Suite("Menu capabilities, live track status, and actionable errors")
struct MenuModelsTests {
    @Test("capabilities hide impossible actions across recording, queued, completed, failed, and no-vault states")
    func capabilitiesMatrix() {
        let recording = MeetingCapabilities(
            status: .recording, hasVault: true, hasNote: true, hasTranscript: false, hasRecording: true, hasUsableProfile: true
        )
        #expect(recording.canOpenNote)
        #expect(!recording.canOpenTranscript)
        #expect(!recording.canNameSpeakers)
        #expect(!recording.canShowRegenerate)
        #expect(!recording.canReprocess)
        #expect(!recording.canStopProcessing)

        let queued = MeetingCapabilities(
            status: .queued, hasVault: true, hasNote: true, hasTranscript: false, hasRecording: true, hasUsableProfile: true
        )
        #expect(queued.canStopProcessing)
        #expect(!queued.canReprocess)

        let noVaultLocalTranscript = MeetingCapabilities(
            status: .completed, hasVault: false, hasNote: false, hasTranscript: true, hasRecording: true, hasUsableProfile: false
        )
        #expect(!noVaultLocalTranscript.canOpenNote)
        #expect(noVaultLocalTranscript.canOpenTranscript)
        #expect(!noVaultLocalTranscript.canNameSpeakers)
        #expect(!noVaultLocalTranscript.canShowRegenerate)
        #expect(noVaultLocalTranscript.canReprocess)

        let completedNoProfile = MeetingCapabilities(
            status: .completed, hasVault: true, hasNote: true, hasTranscript: true, hasRecording: false, hasUsableProfile: false
        )
        #expect(completedNoProfile.canShowRegenerate)
        #expect(!completedNoProfile.canRegenerate)
        #expect(!completedNoProfile.canReprocess)
    }

    @Test("live track status distinguishes waiting, active, quiet, silence, and write failure")
    func liveTrackTransitions() {
        #expect(LiveTrackStatus.evaluate(lastSound: nil, elapsed: 10, writeFailure: nil) == .waiting)
        #expect(LiveTrackStatus.evaluate(lastSound: 25, elapsed: 30, writeFailure: nil) == .active)
        #expect(LiveTrackStatus.evaluate(lastSound: 10, elapsed: 40, writeFailure: nil) == .quiet)
        #expect(LiveTrackStatus.evaluate(lastSound: 10, elapsed: 150, writeFailure: nil) == .silent(minutes: 2))

        let failure = TrackWriteHealth.Failure(track: .me, reason: "Disk full", remedy: "Free disk space")
        #expect(LiveTrackStatus.evaluate(lastSound: 149, elapsed: 150, writeFailure: failure) == .failed(reason: "Disk full"))
    }

    @Test("actionable error sanitizes credentials and produces copyable report")
    func errorSanitization() {
        let error = ActionableError(
            title: "Weekly Sync",
            fullMessage: "HTTP 401 with Bearer secretToken123 and key sk-1234567890abcdef at https://user:pass@api.example.com/v1",
            whatIsSaved: "Transcript is saved.",
            remedy: "Update your API key.",
            meetingID: UUID(),
            canRetry: true
        )
        #expect(!error.technicalDetails.contains("secretToken123"))
        #expect(!error.technicalDetails.contains("sk-1234567890abcdef"))
        #expect(!error.technicalDetails.contains("user:pass"))
        #expect(error.copyableReport.contains("Bearer [REDACTED]"))
        #expect(error.copyableReport.contains("[REDACTED_KEY]"))
        #expect(error.copyableReport.contains("https://[REDACTED]@api.example.com/v1"))
    }
}
