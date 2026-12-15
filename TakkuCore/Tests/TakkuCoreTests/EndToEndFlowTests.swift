import Foundation
import Testing
@testable import TakkuCore

@Suite("End-to-end Meeting flow in temporary Vault")
struct EndToEndFlowTests {
    @Test("import -> Processing -> Meeting note & Transcript -> manual edit -> Regeneration preserves edits and updates Summary")
    func fullFlowWithSimulatedProvider() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "takku-e2e-\(UUID().uuidString)", directoryHint: .isDirectory)
        let vaultMeetings = root.appending(path: "Vault/Meetings", directoryHint: .isDirectory)
        let vaultTranscripts = vaultMeetings.appending(path: "Transcripts", directoryHint: .isDirectory)
        let recordingsDir = root.appending(path: "Recordings", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: vaultTranscripts, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: recordingsDir, withIntermediateDirectories: true)

        let takkuID = UUID()
        let startedAt = Date(timeIntervalSince1970: 1_794_000_000)
        let noteName = "2026-11-10 0900 - Architecture Review"
        let transcriptName = "\(noteName) (transcript)"
        let noteURL = vaultMeetings.appending(path: "\(noteName).md")
        let transcriptURL = vaultTranscripts.appending(path: "\(transcriptName).md")

        // 1. Initial imported Meeting note + ProcessingRecord
        let initialNote = MeetingNote.initial(takkuID: takkuID, startedAt: startedAt, isImport: true)
        try initialNote.content.write(to: noteURL, atomically: true, encoding: .utf8)

        let recFolder = recordingsDir.appending(path: takkuID.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: recFolder, withIntermediateDirectories: true)
        let profile = ProviderProfile(name: "Simulated", baseURL: "http://localhost:8765/v1", model: "sim", maxContextTokens: 32_000)
        var record = ProcessingRecord(
            takkuID: takkuID, startedAt: startedAt, status: .queued,
            templateName: "Notes", summaryProfile: profile, noteURL: noteURL, importedAt: startedAt
        )
        try record.save(inFolder: recFolder)

        // 2. Processing: write Transcript & Summary via simulated Provider
        let transcript = Transcript(utterances: [
            Utterance(track: .me, start: 0, end: 8, text: "Let's migrate the storage cleanup to an allowlist."),
            Utterance(track: .others, start: 9, end: 18, text: "Agreed, and keep screenshots until verified.", speaker: 1),
        ])
        let transcriptText = transcript.vaultFile(takkuID: takkuID, meetingNoteName: noteName, language: "en")
        try transcriptText.write(to: transcriptURL, atomically: true, encoding: .utf8)

        let template = Template(fileName: "Notes", content: Template.defaultFileContent)
        let firstClient = ChatClient(baseURL: URL(string: "http://localhost:8765/v1")!, apiKey: nil, model: "sim") { req in
            let body = try JSONSerialization.data(withJSONObject: [
                "choices": [["message": ["content": "### Decisions\n- Move cleanup to an allowlist [00:00]"]]]
            ])
            return (body, HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let firstSummary = try await Summarizer(client: firstClient, maxContextTokens: 32_000)
            .summarize(SummaryPrompt(
                template: template, personalNotes: "", transcript: transcript,
                meetingLanguage: "en", vocabulary: .empty, userName: "Tester", participants: []
            ))

        try NoteFileUpdater.update(noteURL) { note in
            note.recordProcessing(
                takkuID: takkuID, duration: 120, language: "en", transcriptName: transcriptName,
                summary: .written(text: firstSummary.text, template: "Notes", provider: "Simulated")
            )
        }
        record.status = .completed
        try record.save(inFolder: recFolder)

        // 3. Manual user edits to both Personal notes and Transcript
        let editedNote = try String(contentsOf: noteURL, encoding: .utf8) + "\nManual follow-up: check CI release build.\n"
        try editedNote.write(to: noteURL, atomically: true, encoding: .utf8)
        let editedTranscript = try String(contentsOf: transcriptURL, encoding: .utf8)
            .replacingOccurrences(of: "allowlist", with: "strict allowlist")
        try editedTranscript.write(to: transcriptURL, atomically: true, encoding: .utf8)

        // 4. Regeneration from current Transcript
        let (parsedTranscript, parsedLang) = Transcript.parse(vaultFile: try String(contentsOf: transcriptURL, encoding: .utf8))
        let noteBeforeRegen = MeetingNote(content: try String(contentsOf: noteURL, encoding: .utf8))
        let secondClient = ChatClient(baseURL: URL(string: "http://localhost:8765/v1")!, apiKey: nil, model: "sim") { req in
            let body = try JSONSerialization.data(withJSONObject: [
                "choices": [["message": ["content": "### Decisions\n- Adopt strict allowlist and verify CI [00:00]"]]]
            ])
            return (body, HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let regenerated = try await Summarizer(client: secondClient, maxContextTokens: 32_000)
            .summarize(SummaryPrompt(
                template: template, personalNotes: noteBeforeRegen.personalNotes, transcript: parsedTranscript,
                meetingLanguage: parsedLang, vocabulary: .empty, userName: "Tester", participants: []
            ))
        try NoteFileUpdater.update(noteURL) { note in
            note.recordRegeneration(
                takkuID: takkuID, transcriptName: transcriptName,
                summary: .written(text: regenerated.text, template: "Notes", provider: "Simulated")
            )
        }

        let finalNote = MeetingNote(content: try String(contentsOf: noteURL, encoding: .utf8))
        #expect(finalNote.summary?.contains("strict allowlist") == true)
        #expect(finalNote.personalNotes.contains("Manual follow-up: check CI release build."))
        #expect(try String(contentsOf: transcriptURL, encoding: .utf8).contains("strict allowlist"))
    }
}
