import Foundation
import Testing
@testable import TakkuCore

@Suite("Summary pipeline guarantees")
struct SummaryPipelineTests {
    private func stubClient(reply: String? = nil, statusCode: Int = 200) -> ChatClient {
        ChatClient(baseURL: URL(string: "https://x.example/v1")!, apiKey: nil, model: "m") { request in
            let response = HTTPURLResponse(
                url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: nil
            )!
            if let reply {
                let body = try JSONSerialization.data(withJSONObject: [
                    "choices": [["message": ["content": reply]]]
                ])
                return (body, response)
            }
            return (Data(#"{"error":{"message":"Provider unreachable"}}"#.utf8), response)
        }
    }

    @Test("success, failure, and concurrent edits preserve Personal notes and never replace a valid Summary with an error")
    func sharedSaveGuarantees() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "takku-summary-pipe-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let takkuID = UUID()
        let noteURL = dir.appending(path: "2026-11-05 1000 - Standup.md")
        let initial = MeetingNote.initial(takkuID: takkuID, startedAt: Date(timeIntervalSince1970: 1_793_870_000))
        try (initial.content + "\nUser note before summary.\n").write(to: noteURL, atomically: true, encoding: .utf8)

        let transcript = Transcript(utterances: [
            Utterance(track: .me, start: 0, end: 5, text: "We decided to ship v2 on Friday.")
        ])
        let template = Template(fileName: "Notes", content: Template.defaultFileContent)
        let prompt = SummaryPrompt(
            template: template, personalNotes: "User note before summary.", transcript: transcript,
            meetingLanguage: "en", vocabulary: .empty, userName: "Alice", participants: []
        )

        // 1. Successful Summary with concurrent editor save during write
        let goodSummary = try await Summarizer(
            client: stubClient(reply: "### Decisions\n- Ship v2 on Friday [00:00]"),
            maxContextTokens: 32_000
        ).summarize(prompt)

        var simulatedEdit = false
        try NoteFileUpdater.update(noteURL, beforeWriteHook: {
            if !simulatedEdit {
                simulatedEdit = true
                let current = try String(contentsOf: noteURL, encoding: .utf8)
                try (current + "\nAdded during model wait.\n").write(to: noteURL, atomically: true, encoding: .utf8)
            }
        }) { note in
            note.recordProcessing(
                takkuID: takkuID, duration: 60, language: "en", transcriptName: "Standup (transcript)",
                summary: .written(text: goodSummary.text, template: "Notes", provider: "Ollama")
            )
        }

        let afterSuccess = MeetingNote(content: try String(contentsOf: noteURL, encoding: .utf8))
        #expect(afterSuccess.summary?.contains("Ship v2 on Friday") == true)
        #expect(afterSuccess.personalNotes.contains("User note before summary."))
        #expect(afterSuccess.personalNotes.contains("Added during model wait."))

        // 2. Failed Regeneration must leave the previous valid Summary and Personal notes untouched
        do {
            _ = try await Summarizer(client: stubClient(reply: nil, statusCode: 500), maxContextTokens: 32_000)
                .summarize(prompt)
            Issue.record("Expected failure")
        } catch {
            try NoteFileUpdater.update(noteURL) { note in
                note.recordRegeneration(
                    takkuID: takkuID, transcriptName: "Standup (transcript)",
                    summary: .failed(reason: "Provider unreachable")
                )
            }
        }

        let afterFailure = MeetingNote(content: try String(contentsOf: noteURL, encoding: .utf8))
        #expect(afterFailure.summary == afterSuccess.summary)
        #expect(afterFailure.personalNotes == afterSuccess.personalNotes)
    }
}
