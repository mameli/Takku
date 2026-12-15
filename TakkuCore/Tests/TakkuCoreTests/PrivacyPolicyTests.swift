import Foundation
import Testing
@testable import TakkuCore

@Suite("Provider data disclosure and Summary log policy")
struct PrivacyPolicyTests {
    @Test("discloses local transcription, remote/CLI/Apple/local destinations, and ADR 0011 screenshot guarantee")
    func providerDisclosures() {
        let transcriptOnly = ProviderDataDisclosure.describe(nil)
        #expect(transcriptOnly.location == .none)
        #expect(transcriptOnly.transcription.contains("locally"))
        #expect(transcriptOnly.screenshotsNote.contains("never sent"))

        let apple = ProviderDataDisclosure.describe(
            ProviderProfile(name: "Apple Intelligence", baseURL: AppleIntelligence.baseURL, model: "", maxContextTokens: 4096)
        )
        #expect(apple.location == .appleIntelligence)
        #expect(apple.dataSent.contains("Personal notes"))
        #expect(apple.dataSent.contains("participants"))

        let local = ProviderDataDisclosure.describe(
            ProviderProfile(name: "Ollama", baseURL: "http://localhost:11434/v1", model: "gemma3", maxContextTokens: 32_000)
        )
        #expect(local.location == .localMac)

        let remote = ProviderDataDisclosure.describe(
            ProviderProfile(name: "Mistral", baseURL: "https://api.mistral.ai/v1", model: "mistral-small", maxContextTokens: 128_000)
        )
        #expect(remote.location == .remoteEndpoint(host: "api.mistral.ai"))
        #expect(remote.residencyNote.contains("cannot be verified"))

        let cli = ProviderDataDisclosure.describe(AgentCLI.claude.profile())
        #expect(cli.location == .agentCLI(name: AgentCLI.claude.name))
        #expect(cli.residencyNote.contains("does not mean the model is local"))
    }

    @Test("fresh installs default Summary log off while upgrades preserve explicit or implicit choices")
    func summaryLogDefaults() {
        #expect(SummaryLogPolicy.resolvedDefault(explicitPreference: nil, isExistingInstallation: false) == false)
        #expect(SummaryLogPolicy.resolvedDefault(explicitPreference: nil, isExistingInstallation: true) == true)
        #expect(SummaryLogPolicy.resolvedDefault(explicitPreference: false, isExistingInstallation: true) == false)
        #expect(SummaryLogPolicy.resolvedDefault(explicitPreference: true, isExistingInstallation: false) == true)
    }

    @Test("temporary Summary log activation enables logging until expiry and reverts to previous state across restarts")
    func temporarySummaryLogWindow() {
        let start = Date(timeIntervalSince1970: 1_791_000_000)
        var policy = SummaryLogPolicy(permanentEnabled: false)
        #expect(!policy.isEnabled(at: start))

        policy.enableTemporarily(for: 3600, now: start)
        #expect(policy.isTemporarilyActive(at: start))
        #expect(policy.isEnabled(at: start.addingTimeInterval(1800)))

        // After expiry (simulating app restart with persisted timestamps), reconciles back to false.
        let afterExpiry = start.addingTimeInterval(3601)
        #expect(!policy.isEnabled(at: afterExpiry))
        policy.reconcile(at: afterExpiry)
        #expect(!policy.isTemporarilyActive(at: afterExpiry))
        #expect(!policy.permanentEnabled)
        #expect(policy.temporaryUntil == nil)
    }
}
