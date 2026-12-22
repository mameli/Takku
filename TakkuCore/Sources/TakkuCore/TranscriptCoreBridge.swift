import Foundation
@_exported import TranscriptCore

extension AppIdentity {
    public static let takku = AppIdentity(
        name: "Takku",
        slug: "takku",
        systemPrompt: """
            You write text for Takku, an app for meeting notes. You have no tools and you are not working \
            on code: reply only with the text the instructions ask for, nothing before or after it.
            """
    )
}

extension AgentCLI {
    /// A new Profile for this CLI, using its unified defaults and Takku's context budget.
    public func profile() -> ProviderProfile {
        ProviderProfile(
            name: name,
            baseURL: baseURL,
            model: "",
            maxContextTokens: Self.contextTokens,
            reasoning: defaultReasoning
        )
    }

    public func executable(refresh: Bool = false) async -> URL? {
        await executable(identity: .takku, refresh: refresh)
    }
}

extension AgentCLI.Runner {
    public init(
        _ cli: AgentCLI,
        locate: (@Sendable () async -> URL?)? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        timeout: Duration = .seconds(900),
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.init(cli, identity: .takku, locate: locate, environment: environment, timeout: timeout, log: log)
    }

    public func client(for profile: ProviderProfile) -> ChatClient {
        client(model: profile.model, reasoning: profile.reasoning)
    }
}

extension ProviderProfile {
    /// The agent CLI the Profile runs, `nil` for any other Provider.
    public var agentCLI: AgentCLI? { AgentCLI.from(baseURL: baseURL) }
}

extension ChatClient {
    /// Longer retry pauses for asynchronous meeting processing.
    public static let retryWaits: [Duration] = RetryPolicy.batch.waits

    /// The same client, with every request and its reply also copied to the Summary log as `kind`.
    public func recording(into log: SummaryLog.Recorder, as kind: SummaryLog.Call.Kind) -> ChatClient {
        withTransport { transport in
            { request in
                let started = ContinuousClock.now
                let seconds = { (ContinuousClock.now - started) / .seconds(1) }
                do {
                    let (data, response) = try await transport(request)
                    await log.append(SummaryLog.Call(
                        kind: kind, request: request.httpBody ?? Data(), response: data, status: response.statusCode,
                        seconds: seconds(), error: nil
                    ))
                    return (data, response)
                } catch {
                    await log.append(SummaryLog.Call(
                        kind: kind, request: request.httpBody ?? Data(), response: nil, status: nil,
                        seconds: seconds(), error: error.localizedDescription
                    ))
                    throw error
                }
            }
        }
    }

    public func retrying(
        after waits: [Duration] = ChatClient.retryWaits,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) -> ChatClient {
        retrying(policy: RetryPolicy(waits: waits, longestWait: RetryPolicy.batch.longestWait), sleep: sleep)
    }
}

extension Vocabulary {
    /// Convenience initializer matching Takku's historical parameter label.
    public init(fileContent: String) {
        self.init(text: fileContent)
    }

    /// What Takku writes when the user opens the Vocabulary and the file does not exist yet.
    public static let exampleFileContent = Vocabulary.fileTemplate(
        intro: "Names, acronyms and technical words that speech recognition gets wrong. Takku uses them in the Summary and fixes the variants in the Transcript.",
        example: "Scaleway = scale uai | our EU cloud provider"
    )
}
