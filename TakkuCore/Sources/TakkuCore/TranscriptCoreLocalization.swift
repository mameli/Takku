import Foundation
import TranscriptCore

extension ReasoningEffort {
    /// Localized display name from the app's string catalog (`Localizable.xcstrings`).
    public var localizedDisplayName: String {
        switch self {
        case .off: String(localized: "Off")
        case .low: String(localized: "Low")
        case .medium: String(localized: "Medium")
        case .high: String(localized: "High")
        }
    }
}

extension ExtraParameters.Problem {
    /// Localized error text from the app's string catalog (`Localizable.xcstrings`).
    public var localizedMessage: String {
        switch self {
        case .notJSON:
            String(localized: "Extra parameters: this is not valid JSON.")
        case .notAnObject:
            String(localized: "Extra parameters: write a JSON object, between { and }.")
        case .reserved(let key):
            String(localized: "Extra parameters: \"\(key)\" is set by Takku and cannot be replaced.")
        }
    }
}

extension AgentCLI.Failure {
    /// Localized error text from the app's string catalog (`Localizable.xcstrings`).
    public var localizedMessage: String {
        switch self {
        case .notInstalled(.pi):
            String(localized: "Pi is not installed: install it with \(AgentCLI.pi.installCommand) in Terminal, then run pi and sign in with /login.")
        case .notSignedIn(.pi):
            String(localized: "Pi is not signed in to this model's provider: run pi in Terminal and sign in with /login, then try again.")
        case .notInstalled(.antigravity):
            String(localized: "Antigravity is not installed: install it with \(AgentCLI.antigravity.installCommand) in Terminal, then run agy and sign in.")
        case .notSignedIn(.antigravity):
            String(localized: "Antigravity is not signed in: run agy in Terminal and sign in, then try again.")
        case .notInstalled(let cli):
            String(localized: "\(cli.name) is not installed: install it with \(cli.installCommand) in Terminal, then sign in with \(cli.signInCommand).")
        case .notSignedIn(let cli):
            String(localized: "\(cli.name) is not signed in: run \(cli.signInCommand) in Terminal, then try again.")
        case .timedOut(let cli):
            String(localized: "\(cli.name) did not answer within 15 minutes.")
        case .emptyReply(let cli):
            String(localized: "\(cli.name) finished without writing anything.")
        case .noModel(let cli):
            String(localized: "\(cli.name) needs a model: choose one in its Profile in Settings → Summary.")
        case .invalidModel(let cli, let model):
            String(localized: "\"\(model)\" is not a model name for \(cli.name): choose one in its Profile in Settings → Summary.")
        case .failed(let cli, let reason):
            String(localized: "\(cli.name): \(reason)")
        case .unknownOption(let cli, let reason):
            String(localized: "\(cli.name) does not know an option Takku uses (\(reason)): update \(cli.name) and Takku, then try again.")
        }
    }
}

extension ChatClient.Failure {
    /// Localized error text from the app's string catalog (`Localizable.xcstrings`).
    public func localizedMessage(isTakkuCredit: Bool = false) -> String {
        switch self {
        case .http(let status, let message, let reasoning, let hasExtraParameters):
            Self.withProfileSettings(
                String(localized: "The provider answered with error \(status): \(message)"),
                reasoning,
                hasExtraParameters
            )
        case .emptyReply:
            String(localized: "The provider returned no text.")
        case .truncated:
            String(localized: "The model's reply was cut off by the length limit.")
        case .responseFailed(let message):
            String(localized: "The provider could not complete the response: \(message)")
        case .paymentRequired(let message):
            if isTakkuCredit {
                String(localized: "Your Takku Credit is used up. Add credit in Settings → Summary, then choose Regenerate Summary.")
            } else {
                String(localized: "The provider answered with error \(402): \(message)")
            }
        case .localServerNotRunning(let address, 11434):
            String(localized: "Nothing answers at \(address): Ollama is not open. Ollama is a separate app that Takku does not install: get it from ollama.com, open it, then try again.")
        case .localServerNotRunning(let address, 1234):
            String(localized: "Nothing answers at \(address): LM Studio's server is not running. Start it in LM Studio's Developer tab, then try again.")
        case .localServerNotRunning(let address, _):
            String(localized: "Nothing answers at \(address): the server on this Mac (llama.cpp, Ollama or LM Studio) is not running. Takku does not install it: start it, then try again.")
        }
    }

    private static func withProfileSettings(
        _ error: String,
        _ reasoning: ReasoningEffort?,
        _ hasExtraParameters: Bool
    ) -> String {
        let settings: String? = switch (reasoning, hasExtraParameters) {
        case (let reasoning?, true):
            String(localized: "The Profile sets Reasoning: \(reasoning.localizedDisplayName) and Extra parameters.")
        case (let reasoning?, false):
            String(localized: "The Profile sets Reasoning: \(reasoning.localizedDisplayName).")
        case (nil, true):
            String(localized: "The Profile sets Extra parameters.")
        case (nil, false):
            nil
        }
        guard let settings else { return error }
        // A message cut at 300 characters ends with "…": no full stop after it.
        return error + (error.last.map { ".!?…".contains($0) } == true ? " " : ". ") + settings
    }
}

extension ProviderProfile {
    /// Returns the localized user-facing message for `TranscriptCore` errors using Takku's string catalog.
    public func userFacingMessage(for error: any Error) -> String {
        switch error {
        case let failure as ChatClient.Failure:
            failure.localizedMessage(isTakkuCredit: isTakkuCredit)
        case let failure as AgentCLI.Failure:
            failure.localizedMessage
        case let problem as ExtraParameters.Problem:
            problem.localizedMessage
        default:
            error.localizedDescription
        }
    }
}
