import Foundation
import Testing
@testable import TakkuCore

@Suite("Recoverable note save")
struct NoteFileUpdaterTests {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "takku-note-save-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("concurrent editor save is detected and update is reapplied without losing personal notes")
    func concurrentSaveReappliesOnLatestVersion() throws {
        let dir = try tempDir()
        let noteURL = dir.appending(path: "Meeting.md")
        let id = UUID()
        let initial = MeetingNote.initial(takkuID: id, startedAt: Date(timeIntervalSince1970: 1_791_000_000))
        try initial.content.write(to: noteURL, atomically: true, encoding: .utf8)

        var simulatedOnce = false
        try NoteFileUpdater.update(noteURL, beforeWriteHook: {
            if !simulatedOnce {
                simulatedOnce = true
                // Editor appends personal notes while Takku is preparing its update.
                let updated = initial.content + "\nMy important personal note.\n"
                try updated.write(to: noteURL, atomically: true, encoding: .utf8)
            }
        }) { note in
            note.recordProcessing(
                takkuID: id, duration: 120, language: "en", transcriptName: "T",
                summary: .written(text: "Generated summary.", template: "Notes", provider: "Ollama")
            )
        }

        let finalContent = try String(contentsOf: noteURL, encoding: .utf8)
        let finalNote = MeetingNote(content: finalContent)
        #expect(finalNote.summary == "Generated summary.")
        #expect(finalNote.personalNotes.contains("My important personal note."))
    }

    @Test("persistent conflict refuses to overwrite user edits")
    func persistentConflictDoesNotOverwrite() throws {
        let dir = try tempDir()
        let noteURL = dir.appending(path: "Meeting.md")
        let id = UUID()
        let initial = MeetingNote.initial(takkuID: id, startedAt: Date(timeIntervalSince1970: 1_791_000_000))
        try initial.content.write(to: noteURL, atomically: true, encoding: .utf8)

        var editCounter = 0
        #expect(throws: NoteFileUpdater.UpdateError.concurrentModification("Meeting.md")) {
            try NoteFileUpdater.update(noteURL, maxAttempts: 3, beforeWriteHook: {
                editCounter += 1
                let edited = initial.content + "\nLive edit \(editCounter)\n"
                try edited.write(to: noteURL, atomically: true, encoding: .utf8)
            }) { note in
                note.recordProcessing(
                    takkuID: id, duration: 60, language: "en", transcriptName: "T",
                    summary: .written(text: "Summary", template: "Notes", provider: "Ollama")
                )
            }
        }

        let content = try String(contentsOf: noteURL, encoding: .utf8)
        #expect(content.contains("Live edit 3"))
        #expect(!content.contains("Summary"))
    }

    @Test("write error leaves previous complete note intact and a subsequent retry succeeds")
    func writeFailureLeavesNoteIntactAndRetrySucceeds() throws {
        let dir = try tempDir()
        let noteURL = dir.appending(path: "Meeting.md")
        let id = UUID()
        let initial = MeetingNote.initial(takkuID: id, startedAt: Date(timeIntervalSince1970: 1_791_000_000))
        let withPersonalNotes = initial.content + "\nKeep this safe.\n"
        try withPersonalNotes.write(to: noteURL, atomically: true, encoding: .utf8)

        struct DiskError: Error {}

        #expect(throws: DiskError.self) {
            try NoteFileUpdater.update(noteURL, writeTemp: { _, _ in
                throw DiskError()
            }) { note in
                note.recordProcessing(
                    takkuID: id, duration: 60, language: "en", transcriptName: "T",
                    summary: .written(text: "First try", template: "Notes", provider: "Ollama")
                )
            }
        }

        // Original file is completely untouched.
        #expect(try String(contentsOf: noteURL, encoding: .utf8) == withPersonalNotes)

        // Subsequent retry succeeds cleanly.
        try NoteFileUpdater.update(noteURL) { note in
            note.recordProcessing(
                takkuID: id, duration: 60, language: "en", transcriptName: "T",
                summary: .written(text: "Second try succeeded.", template: "Notes", provider: "Ollama")
            )
        }

        let recovered = MeetingNote(content: try String(contentsOf: noteURL, encoding: .utf8))
        #expect(recovered.summary == "Second try succeeded.")
        #expect(recovered.personalNotes.contains("Keep this safe."))
    }

    @Test("preserves symlink target, creation date, and unmanaged content")
    func preservesSymlinkAndCreationDate() throws {
        let dir = try tempDir()
        let realURL = dir.appending(path: "RealMeeting.md")
        let linkURL = dir.appending(path: "LinkedMeeting.md")
        let id = UUID()
        let initial = MeetingNote.initial(takkuID: id, startedAt: Date(timeIntervalSince1970: 1_791_000_000))
        try (initial.content + "\nUser text.\n").write(to: realURL, atomically: true, encoding: .utf8)

        let originalCreation = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.creationDate: originalCreation], ofItemAtPath: realURL.path(percentEncoded: false))
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: realURL)

        try NoteFileUpdater.update(linkURL) { note in
            note.recordProcessing(
                takkuID: id, duration: 60, language: "en", transcriptName: "T",
                summary: .written(text: "Updated via link.", template: "Notes", provider: "Ollama")
            )
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: linkURL.path(percentEncoded: false))
        #expect(attrs[.type] as? FileAttributeType == .typeSymbolicLink)
        let realCreation = try realURL.resourceValues(forKeys: [.creationDateKey]).creationDate
        #expect(realCreation == originalCreation)
        let updated = MeetingNote(content: try String(contentsOf: realURL, encoding: .utf8))
        #expect(updated.summary == "Updated via link.")
        #expect(updated.personalNotes.contains("User text."))
    }
}
