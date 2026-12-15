import Foundation
import Testing
@testable import TakkuCore

@Suite("Recording cleanup")
struct RecordingCleanupTests {
    let now = Date(timeIntervalSince1970: 1_791_117_000)
    let day: TimeInterval = 86_400

    private func makeTempRoot() throws -> (root: URL, recordings: URL, vaultScreenshots: URL) {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "takku-cleanup-\(UUID().uuidString)", directoryHint: .isDirectory)
        let recordings = root.appending(path: "Recordings", directoryHint: .isDirectory)
        let vaultScreenshots = root.appending(path: "Vault/Meetings/Screenshots", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: recordings, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: vaultScreenshots, withIntermediateDirectories: true)
        return (root, recordings, vaultScreenshots)
    }

    @discardableResult
    private func createRecordingFolder(
        in recordings: URL,
        id: UUID = UUID(),
        daysAgo: Double,
        status: ProcessingRecord.Status = .completed
    ) throws -> (id: UUID, folder: URL) {
        let folder = recordings.appending(path: id.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let startedAt = now.addingTimeInterval(-daysAgo * day)
        let record = ProcessingRecord(
            takkuID: id, startedAt: startedAt, status: status, templateName: "Notes",
            summaryProfile: nil, noteURL: nil, importedAt: startedAt
        )
        try record.save(inFolder: folder)
        let recording = Recording(meetingID: id, startedAt: startedAt, endedAt: startedAt.addingTimeInterval(60), segments: [])
        try recording.save(inFolder: folder)
        try Data("audio-bytes".utf8).write(to: folder.appending(path: "me-001.m4a"))
        try Data("{}".utf8).write(to: folder.appending(path: "me-001.m4a.json"))
        try Data("{}".utf8).write(to: folder.appending(path: RecordingCleanup.speakersCacheFileName))
        try Data("local transcript".utf8).write(to: folder.appending(path: Transcript.recordingCopyFileName))
        return (id, folder)
    }

    @Test("without a Vault, audio and caches are deleted while local Transcript, Screenshots and unknown files stay")
    func missingVaultPreservesUniqueCopies() throws {
        let (_, recordings, _) = try makeTempRoot()
        let (_, folder) = try createRecordingFolder(in: recordings, daysAgo: 10)
        let shots = folder.appending(path: Screenshot.folderName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        let shotName = "2026-10-04 1430 - 1m00s.jpg"
        try Data("jpeg-data".utf8).write(to: shots.appending(path: shotName))
        try Data("custom-note".utf8).write(to: folder.appending(path: "custom.txt"))

        let result = RecordingCleanup.clean(
            recordingsDirectory: recordings,
            olderThanDays: 7,
            now: now,
            vaultScreenshotsFolder: nil,
            hasVerifiedVaultTranscript: { _, _ in .success(false) }
        )

        #expect(result.problems.isEmpty)
        #expect(result.deletedFiles == 3)
        #expect(result.freedBytes > 0)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "me-001.m4a").path))
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "me-001.m4a.json").path))
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "speakers.json").path))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: Transcript.recordingCopyFileName).path))
        #expect(FileManager.default.fileExists(atPath: shots.appending(path: shotName).path))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "custom.txt").path))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: Recording.fileName).path))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: ProcessingRecord.fileName).path))
    }

    @Test("screenshots are deleted only when an identical copy exists in the Vault; partial copy or mismatch keeps originals")
    func partialAndMismatchedScreenshots() throws {
        let (_, recordings, vaultShots) = try makeTempRoot()
        let (_, folder) = try createRecordingFolder(in: recordings, daysAgo: 10)
        let shots = folder.appending(path: Screenshot.folderName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)

        let verifiedName = "2026-10-04 1430 - 1m00s.jpg"
        let missingName = "2026-10-04 1430 - 2m00s.jpg"
        let mismatchName = "2026-10-04 1430 - 3m00s.jpg"
        let unknownName = "keep-me.png"

        try Data("identical-bytes".utf8).write(to: shots.appending(path: verifiedName))
        try Data("identical-bytes".utf8).write(to: vaultShots.appending(path: verifiedName))

        try Data("only-local".utf8).write(to: shots.appending(path: missingName))

        try Data("local-version".utf8).write(to: shots.appending(path: mismatchName))
        try Data("other-version".utf8).write(to: vaultShots.appending(path: mismatchName))

        try Data("user-file".utf8).write(to: shots.appending(path: unknownName))

        let result = RecordingCleanup.clean(
            recordingsDirectory: recordings,
            olderThanDays: 7,
            now: now,
            vaultScreenshotsFolder: vaultShots,
            hasVerifiedVaultTranscript: { _, _ in .success(true) }
        )

        #expect(result.problems.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: shots.appending(path: verifiedName).path))
        #expect(FileManager.default.fileExists(atPath: shots.appending(path: missingName).path))
        #expect(FileManager.default.fileExists(atPath: shots.appending(path: mismatchName).path))
        #expect(FileManager.default.fileExists(atPath: shots.appending(path: unknownName).path))
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: Transcript.recordingCopyFileName).path))
    }

    @Test("manual Delete audio (0 days) deletes all verified copies and removes empty screenshots folder, leaving pending Meetings untouched")
    func manualDeleteAndPendingProtection() throws {
        let (_, recordings, vaultShots) = try makeTempRoot()
        let (_, concluded) = try createRecordingFolder(in: recordings, daysAgo: 0.1, status: .completed)
        let (_, pending) = try createRecordingFolder(in: recordings, daysAgo: 10, status: .processing)

        let shots = concluded.appending(path: Screenshot.folderName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        let shotName = "2026-10-04 1430 - 1m00s.jpg"
        try Data("same".utf8).write(to: shots.appending(path: shotName))
        try Data("same".utf8).write(to: vaultShots.appending(path: shotName))

        let result = RecordingCleanup.clean(
            recordingsDirectory: recordings,
            olderThanDays: 0,
            now: now,
            vaultScreenshotsFolder: vaultShots,
            hasVerifiedVaultTranscript: { _, _ in .success(true) }
        )

        #expect(result.problems.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: shots.path))
        #expect(!FileManager.default.fileExists(atPath: concluded.appending(path: "me-001.m4a").path))
        #expect(FileManager.default.fileExists(atPath: pending.appending(path: "me-001.m4a").path))
    }

    @Test("ambiguous Vault transcript error is reported and preserves local Transcript")
    func duplicateVaultTranscriptPreservesLocalCopy() throws {
        let (_, recordings, vaultShots) = try makeTempRoot()
        let (_, folder) = try createRecordingFolder(in: recordings, daysAgo: 10)

        struct AmbiguousError: LocalizedError {
            var errorDescription: String? { "Multiple Transcript copies found in Vault." }
        }

        let result = RecordingCleanup.clean(
            recordingsDirectory: recordings,
            olderThanDays: 7,
            now: now,
            vaultScreenshotsFolder: vaultShots,
            hasVerifiedVaultTranscript: { _, _ in .failure(AmbiguousError()) }
        )

        #expect(result.problems.contains("Multiple Transcript copies found in Vault."))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: Transcript.recordingCopyFileName).path))
    }

    @Test("automatic cleanup respects only the kept Recording among two expired ones")
    func keptRecordingSurvivesAutomaticCleanup() throws {
        let (_, recordings, vaultShots) = try makeTempRoot()
        let (_, unprotected) = try createRecordingFolder(in: recordings, daysAgo: 10)
        let (_, protected) = try createRecordingFolder(in: recordings, daysAgo: 10)

        var record = try ProcessingRecord.load(fromFolder: protected)
        record.keepRecording = true
        try record.save(inFolder: protected)

        let result = RecordingCleanup.clean(
            recordingsDirectory: recordings,
            olderThanDays: 7,
            now: now,
            respectKeepList: true,
            vaultScreenshotsFolder: vaultShots,
            hasVerifiedVaultTranscript: { _, _ in .success(true) }
        )

        #expect(result.problems.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: unprotected.appending(path: "me-001.m4a").path))
        #expect(FileManager.default.fileExists(atPath: protected.appending(path: "me-001.m4a").path))
    }
}
