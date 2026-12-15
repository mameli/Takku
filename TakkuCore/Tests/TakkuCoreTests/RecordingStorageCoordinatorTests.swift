import Foundation
import Testing
@testable import TakkuCore

@Suite("Recording storage coordinator")
struct RecordingStorageCoordinatorTests {
    @Test("measures empty and populated archives off the main thread and protects active Processing IDs")
    func sizeAndProtectedCleanup() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "takku-coord-\(UUID().uuidString)", directoryHint: .isDirectory)
        let recordings = root.appending(path: "Recordings", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: recordings, withIntermediateDirectories: true)

        let coordinator = RecordingStorageCoordinator()
        #expect(await coordinator.audioSize(in: recordings) == .loaded(0))

        let activeID = UUID()
        let oldID = UUID()
        let now = Date(timeIntervalSince1970: 1_791_117_000)
        let tenDaysAgo = now.addingTimeInterval(-10 * 86_400)

        for id in [activeID, oldID] {
            let folder = recordings.appending(path: id.uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let record = ProcessingRecord(
                takkuID: id, startedAt: tenDaysAgo, status: .completed, templateName: "Notes",
                summaryProfile: nil, noteURL: nil, importedAt: tenDaysAgo
            )
            try record.save(inFolder: folder)
            let recording = Recording(meetingID: id, startedAt: tenDaysAgo, endedAt: tenDaysAgo.addingTimeInterval(60), segments: [])
            try recording.save(inFolder: folder)
            try Data(repeating: 7, count: 1024).write(to: folder.appending(path: "me-001.m4a"))
        }

        #expect(await coordinator.audioSize(in: recordings) == .loaded(2048))

        let result = await coordinator.clean(
            recordingsDirectory: recordings,
            olderThanDays: 7,
            now: now,
            activeProtectedIDs: [activeID],
            respectKeepList: true,
            vaultScreenshotsFolder: nil,
            hasVerifiedVaultTranscript: { _, _ in .success(true) }
        )

        #expect(result?.problems.isEmpty == true)
        #expect(result?.freedBytes == 1024)
        #expect(await coordinator.audioSize(in: recordings) == .loaded(1024))
        #expect(FileManager.default.fileExists(atPath: recordings.appending(path: "\(activeID.uuidString)/me-001.m4a").path))
        #expect(!FileManager.default.fileExists(atPath: recordings.appending(path: "\(oldID.uuidString)/me-001.m4a").path))
    }
}
