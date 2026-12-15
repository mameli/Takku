import Foundation

/// Clear, verifiable disclosure of where Meeting data is processed for a given Summary Profile
/// (or Transcript only), distinguishing local transcription from Summary generation and never
/// claiming unverified geographic residency or treating CLI agents as local (ADR 0001, ADR 0011).
public struct ProviderDataDisclosure: Equatable, Sendable {
    public enum ProcessingLocation: Equatable, Sendable {
        case none
        case localMac
        case appleIntelligence
        case remoteEndpoint(host: String)
        case agentCLI(name: String)
    }

    public let transcription: String
    public let location: ProcessingLocation
    public let destinationSummary: String
    public let dataSent: String
    public let screenshotsNote: String
    public let residencyNote: String

    public static func describe(_ profile: ProviderProfile?) -> ProviderDataDisclosure {
        let transcription = "Transcription always runs locally on this Mac."
        let screenshotsNote = "Screenshots and their file names are never sent to the model."

        guard let profile else {
            return ProviderDataDisclosure(
                transcription: transcription,
                location: .none,
                destinationSummary: "Transcript only: no Summary is generated and nothing is sent to any Summary Provider.",
                dataSent: "None (stays on this Mac and in your notes folder).",
                screenshotsNote: screenshotsNote,
                residencyNote: "All processing stays on this Mac."
            )
        }

        let dataSent = "Transcript text, Template instructions, Vocabulary, Personal notes (when present), and invited participants (when present)."

        if profile.isAppleIntelligence {
            return ProviderDataDisclosure(
                transcription: transcription,
                location: .appleIntelligence,
                destinationSummary: "Summary uses Apple Intelligence (on-device when possible; macOS may use Private Cloud Compute).",
                dataSent: dataSent,
                screenshotsNote: screenshotsNote,
                residencyNote: "Data handling follows Apple Intelligence's system privacy terms; Takku cannot verify cloud routing."
            )
        }

        if let cli = profile.agentCLI {
            return ProviderDataDisclosure(
                transcription: transcription,
                location: .agentCLI(name: cli.name),
                destinationSummary: "Summary runs through the \(cli.name) CLI on this Mac, which forwards prompts to its configured Provider (\(profile.model.isEmpty ? "default model" : profile.model)).",
                dataSent: dataSent,
                screenshotsNote: screenshotsNote,
                residencyNote: "Running the CLI locally does not mean the model is local. Geographic data residency depends on your \(cli.name) account and is not verifiable by Takku."
            )
        }

        let trimmed = profile.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = URL(string: trimmed)?.host ?? trimmed
        if Self.isLocalHost(host) {
            return ProviderDataDisclosure(
                transcription: transcription,
                location: .localMac,
                destinationSummary: "Summary is sent to a local server on this Mac (\(host), model \(profile.model.isEmpty ? "not set" : profile.model)).",
                dataSent: dataSent,
                screenshotsNote: screenshotsNote,
                residencyNote: "Processed on this Mac (unless your local server forwards requests elsewhere)."
            )
        }

        return ProviderDataDisclosure(
            transcription: transcription,
            location: .remoteEndpoint(host: host.isEmpty ? "remote server" : host),
            destinationSummary: "Summary is sent over HTTPS to \(host.isEmpty ? "the configured Provider" : host) (model \(profile.model.isEmpty ? "not set" : profile.model)).",
            dataSent: dataSent,
            screenshotsNote: screenshotsNote,
            residencyNote: "Geographic data residency cannot be verified from the server address alone. Check your Provider's terms and region settings."
        )
    }

    private static func isLocalHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        return lower == "localhost" || lower == "127.0.0.1" || lower == "::1" || lower == "[::1]"
    }
}
