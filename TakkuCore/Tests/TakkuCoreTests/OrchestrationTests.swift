import Foundation
import Testing
@testable import TakkuCore

@Suite("Import queue, terminal request dispatcher, and processing queue")
struct OrchestrationTests {
    @Test("ImportQueue serializes menu batches and interleaved terminal requests without polling, isolating file errors")
    @MainActor
    func importQueueSerialization() async {
        var order: [String] = []
        var progressLog: [ImportQueue.Progress?] = []
        let badURL = URL(filePath: "/tmp/corrupt.m4a")

        let queue = ImportQueue(onProgress: { progressLog.append($0) }) { job in
            order.append(job.url.lastPathComponent)
            try await Task.sleep(for: .milliseconds(15))
            if job.url == badURL {
                struct CorruptError: Error {}
                throw CorruptError()
            }
        }

        var failedFiles: [String] = []
        let batchTask = Task {
            await queue.enqueueBatch(
                urls: [URL(filePath: "/tmp/a.m4a"), badURL, URL(filePath: "/tmp/c.m4a")],
                templateName: "Notes",
                profile: nil
            ) { url, _ in
                failedFiles.append(url.lastPathComponent)
            }
        }

        // Interleave a terminal request while the batch is running.
        try? await Task.sleep(for: .milliseconds(5))
        let terminalJob = ImportQueue.Job(
            url: URL(filePath: "/tmp/terminal.m4a"),
            templateName: "Lecture",
            profile: nil,
            title: "From CLI"
        )
        try? await queue.enqueue(terminalJob)
        await batchTask.value

        #expect(queue.isIdle)
        #expect(failedFiles == ["corrupt.m4a"])
        #expect(order.count == 4)
        #expect(Set(order) == ["a.m4a", "corrupt.m4a", "c.m4a", "terminal.m4a"])
        #expect(progressLog.last == .some(nil))
    }

    @Test("AppRequestDispatcher handles malformed and concurrent requests independently of the menu")
    @MainActor
    func requestDispatcherHandlesMalformedAndConcurrent() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "takku-dispatch-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let folder = AppRequestFolder(url: dir)

        let req1 = AppRequest(kind: .regenerate, meetingID: UUID())
        let req2 = AppRequest(kind: .importAudio, meetingID: UUID(), file: "/tmp/ok.m4a")
        let badID = UUID()
        try folder.send(req1)
        try Data("not-json".utf8).write(to: dir.appending(path: "\(badID.uuidString).request.json"))
        try folder.send(req2)

        var handled: [UUID] = []
        var unreadableCount = 0
        let dispatcher = AppRequestDispatcher(
            folder: folder,
            onUnreadable: { _ in unreadableCount += 1 }
        ) { req in
            handled.append(req.id)
            return req.id == req1.id ? "Profile missing" : nil
        }

        // Trigger concurrent drains (like overlapping FSEvents) — each request must execute once.
        async let d1: Void = dispatcher.drain()
        async let d2: Void = dispatcher.drain()
        _ = await (d1, d2)

        #expect(handled.count == 2)
        #expect(Set(handled) == [req1.id, req2.id])
        #expect(unreadableCount == 1)
        #expect(folder.takeAnswer(to: req1.id)?.error == "Profile missing")
        #expect(folder.takeAnswer(to: req2.id)?.error == nil)
        #expect(folder.takeAnswer(to: badID)?.error != nil)
    }

    @Test("ProcessingQueue preserves order and cancelling a queued item does not stop the active or remaining items")
    @MainActor
    func processingQueueCancellationIsolation() async {
        let queue = ProcessingQueue()
        let first = UUID()
        let second = UUID()
        let third = UUID()
        var ran: [UUID] = []

        queue.enqueue(first) {
            try? await Task.sleep(for: .milliseconds(30))
            ran.append(first)
        }
        queue.enqueue(second) {
            ran.append(second)
        }
        queue.enqueue(third) {
            ran.append(third)
        }

        // Cancel only the second (queued) item while the first is running.
        queue.cancel(second)
        await queue.waitUntilIdle()

        #expect(ran == [first, third])
        #expect(queue.pendingCount == 0)
        #expect(queue.activeID == nil)
    }
}
