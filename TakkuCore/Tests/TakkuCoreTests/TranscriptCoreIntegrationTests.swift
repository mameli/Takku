import Foundation
import TakkuCore
import Testing

@Suite("TranscriptCore integration")
struct TranscriptCoreIntegrationTests {
    @Test("Takku uses batch retry schedule and 128k context for agent CLI profiles")
    func policies() {
        #expect(ChatClient.retryWaits == [.seconds(5), .seconds(20)])
        #expect(AppIdentity.takku.slug == "takku")
        for cli in AgentCLI.allCases {
            let profile = cli.profile()
            #expect(profile.agentCLI == cli)
            #expect(profile.maxContextTokens == 128_000)
            #expect(profile.reasoning == cli.defaultReasoning)
            #expect(!profile.runsOnThisMac)
        }
    }

    @Test("Runner.client(for:) runs with Takku's AppIdentity and records to SummaryLog via withTransport")
    func runnerUsesTakkuIdentityAndSummaryLog() async throws {
        let fake = try FakeCLI(.claude, [.init(pattern: "-p*", script: FakeCLI.prints(#"""
            {"type":"result","is_error":false,"result":"OK","usage":{"input_tokens":10,"output_tokens":2}}
            """#))])
        let log = SummaryLog.Recorder()
        let reply = try await fake.runner().client(for: AgentCLI.claude.profile())
            .recording(into: log, as: .single)
            .complete([
                ChatMessage(role: .system, content: "Summarise."),
                ChatMessage(role: .user, content: "Ciao."),
            ])

        #expect(reply == "OK")
        let run = try #require(fake.calls.first)
        #expect(run.value(after: "--system-prompt") == AppIdentity.takku.systemPrompt)
        let response = try #require(await log.calls.first?.response)
        let body = try #require(JSONSerialization.jsonObject(with: response) as? [String: Any])
        #expect((body["agent"] as? [String: Any])?["usage"] as? String == "10 tokens in, 2 out")
    }

    @Test("TranscriptCore errors and reasoning labels map to Takku's string catalog")
    func localizationMapping() {
        let profile = ProviderProfile(name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", model: "m", maxContextTokens: 128_000)
        #expect(profile.userFacingMessage(for: ExtraParameters.Problem.reserved("model")) == #"Extra parameters: "model" is set by Takku and cannot be replaced."#)
        #expect(profile.userFacingMessage(for: AgentCLI.Failure.noModel(.opencode)) == "OpenCode needs a model: choose one in its Profile in Settings → Summary.")
        #expect(profile.userFacingMessage(for: AgentCLI.Failure.unknownOption(.codex, "bad flag")) == "Codex does not know an option Takku uses (bad flag): update Codex and Takku, then try again.")
        #expect(profile.userFacingMessage(for: ChatClient.Failure.http(status: 400, message: "use xhigh", reasoning: .high, hasExtraParameters: true)) == "The provider answered with error 400: use xhigh. The Profile sets Reasoning: High and Extra parameters.")
        #expect(profile.userFacingMessage(for: ChatClient.Failure.localServerNotRunning(address: "localhost:11434", port: 11434)).contains("Takku does not install"))
        #expect(ReasoningEffort.off.localizedDisplayName == "Off")
    }

    @Test("Takku keeps Mu default retries for long meetings")
    func muKeepsDefaultRetries() async throws {
        let fake = try FakeCLI(.mu, [.init(pattern: "--no-tools*", script: FakeCLI.prints(#"""
            {"type":"text_delta","text":"OK"}
            {"type":"done","finish_reason":"stop","model":"copilot/gpt-5.6-luna"}
            """#))])
        var profile = AgentCLI.mu.profile()
        profile.model = "copilot/gpt-5.6-luna"
        let reply = try await fake.runner().client(for: profile).complete([
            ChatMessage(role: .system, content: "Summarise."),
            ChatMessage(role: .user, content: "Ciao."),
        ])
        #expect(reply == "OK")
        let run = try #require(fake.calls.first)
        #expect(!run.arguments.contains("--retries"))
        #expect(run.value(after: "--timeout") == "30")

        let executable = fake.executable
        _ = try await AgentCLI.Runner(.mu, locate: { executable }).client(for: profile).complete([
            ChatMessage(role: .system, content: "Summarise."),
            ChatMessage(role: .user, content: "Ciao."),
        ])
        let defaultRun = try #require(fake.calls.last)
        #expect(!defaultRun.arguments.contains("--retries"))
        #expect(defaultRun.value(after: "--timeout") == "900")
    }
}
