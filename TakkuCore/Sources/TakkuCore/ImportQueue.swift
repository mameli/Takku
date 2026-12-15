import Foundation

/// Serial FIFO queue shared by menu batch imports and terminal `takku import` requests.
/// Runs one file at a time without polling, preserves per-request identity and options,
/// and isolates per-file failures so subsequent files always proceed.
@MainActor
public final class ImportQueue {
    public struct Job: Sendable {
        public let id: UUID
        public let url: URL
        public let meetingID: UUID
        public let templateName: String
        public let profile: ProviderProfile?
        public let title: String?
        public let folder: String?
        public let notes: String?
        public let languages: [String]?
        public let transcriptionModelID: String?
        public let batchIndex: Int
        public let batchTotal: Int

        public init(
            id: UUID = UUID(),
            url: URL,
            meetingID: UUID = UUID(),
            templateName: String,
            profile: ProviderProfile?,
            title: String? = nil,
            folder: String? = nil,
            notes: String? = nil,
            languages: [String]? = nil,
            transcriptionModelID: String? = nil,
            batchIndex: Int = 1,
            batchTotal: Int = 1
        ) {
            self.id = id
            self.url = url
            self.meetingID = meetingID
            self.templateName = templateName
            self.profile = profile
            self.title = title
            self.folder = folder
            self.notes = notes
            self.languages = languages
            self.transcriptionModelID = transcriptionModelID
            self.batchIndex = batchIndex
            self.batchTotal = batchTotal
        }
    }

    public struct Progress: Equatable, Sendable {
        public let fileName: String
        public let index: Int
        public let total: Int
    }

    private struct QueuedItem {
        let job: Job
        let continuation: CheckedContinuation<Void, Error>
    }

    private let runner: @MainActor (Job) async throws -> Void
    private let onProgress: @MainActor (Progress?) -> Void
    private var queue: [QueuedItem] = []
    private var isRunning = false

    public init(
        onProgress: @escaping @MainActor (Progress?) -> Void = { _ in },
        runner: @escaping @MainActor (Job) async throws -> Void
    ) {
        self.onProgress = onProgress
        self.runner = runner
    }

    public var isIdle: Bool { !isRunning && queue.isEmpty }

    /// Enqueues a single import job and awaits its completion in strict FIFO order.
    public func enqueue(_ job: Job) async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.append(QueuedItem(job: job, continuation: continuation))
            if !isRunning {
                startDraining()
            }
        }
    }

    /// Enqueues a batch of URLs from the menu. Each file's error is reported via `onError`
    /// with its filename without stopping the rest of the batch.
    public func enqueueBatch(
        urls: [URL],
        templateName: String,
        profile: ProviderProfile?,
        onError: @escaping @MainActor (URL, Error) -> Void
    ) async {
        let total = urls.count
        for (index, url) in urls.enumerated() {
            let job = Job(
                url: url,
                templateName: templateName,
                profile: profile,
                batchIndex: index + 1,
                batchTotal: total
            )
            do {
                try await enqueue(job)
            } catch {
                onError(url, error)
            }
        }
    }

    private func startDraining() {
        isRunning = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            while !self.queue.isEmpty {
                let next = self.queue.removeFirst()
                self.onProgress(Progress(
                    fileName: next.job.url.lastPathComponent,
                    index: next.job.batchIndex,
                    total: next.job.batchTotal
                ))
                do {
                    try await self.runner(next.job)
                    next.continuation.resume()
                } catch {
                    next.continuation.resume(throwing: error)
                }
            }
            self.isRunning = false
            self.onProgress(nil)
        }
    }
}
