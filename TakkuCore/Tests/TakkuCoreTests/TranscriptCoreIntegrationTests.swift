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
}
