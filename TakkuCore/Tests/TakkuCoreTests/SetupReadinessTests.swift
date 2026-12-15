import Testing
@testable import TakkuCore

@Suite("Setup readiness")
struct SetupReadinessTests {
    @Test("only reports All set when required items (microphone, vault, model) are ready; optional items do not block")
    func readinessEvaluation() {
        let readyWithoutOptionals = SetupReadiness.evaluate(
            microphoneAuthorized: true,
            systemAudioReady: nil,
            vaultConfigured: true,
            transcriptionModelReady: true,
            transcriptionModelProgress: nil,
            transcriptionModelError: nil,
            summaryProfileName: nil,
            notificationsAuthorized: false,
            screenRecordingAuthorized: false
        )
        #expect(readyWithoutOptionals.isReadyToRecord)
        #expect(readyWithoutOptionals.headline == "All set")
        #expect(readyWithoutOptionals.missingRequiredCount == 0)

        let missingMicAndModel = SetupReadiness.evaluate(
            microphoneAuthorized: false,
            systemAudioReady: false,
            vaultConfigured: true,
            transcriptionModelReady: false,
            transcriptionModelProgress: "Downloading 45%",
            transcriptionModelError: nil,
            summaryProfileName: "Ollama",
            notificationsAuthorized: true,
            screenRecordingAuthorized: true
        )
        #expect(!missingMicAndModel.isReadyToRecord)
        #expect(missingMicAndModel.headline == "Almost ready")
        #expect(missingMicAndModel.missingRequiredCount == 2)
    }
}
