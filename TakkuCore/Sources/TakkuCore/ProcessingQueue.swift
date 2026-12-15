import Foundation

/// Serial FIFO queue for Meeting Processing and Regeneration tasks.
/// Isolates queueing, ordering, individual cancellation, and idle waiting from the actual
/// transcription/summary pipeline.
@MainActor
public final class ProcessingQueue {
    private var tail: Task<Void, Never>?
    private var tasks: [UUID: (token: UUID, task: Task<Void, Never>)] = [:]
    public private(set) var pendingCount = 0
    public private(set) var activeID: UUID?

    public init() {}

    public var pendingIDs: Set<UUID> { Set(tasks.keys) }

    public func enqueue(_ id: UUID, work: @escaping @MainActor () async -> Void) {
        let token = UUID()
        let previous = tail
        pendingCount += 1
        let task = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            defer {
                self.pendingCount = max(0, self.pendingCount - 1)
                if self.activeID == id { self.activeID = nil }
                if self.tasks[id]?.token == token { self.tasks[id] = nil }
            }
            guard !Task.isCancelled else { return }
            self.activeID = id
            await work()
        }
        tasks[id] = (token, task)
        tail = task
    }

    /// Cancels a single queued or running item without stopping any other item in the queue.
    public func cancel(_ id: UUID) {
        tasks[id]?.task.cancel()
    }

    /// Cancels the currently running item, if any.
    public func cancelActive() {
        guard let activeID else { return }
        cancel(activeID)
    }

    public func waitUntilIdle() async {
        while let current = tail {
            await current.value
            if pendingCount == 0 { break }
        }
    }
}
