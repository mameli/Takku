import Foundation

/// Decoupled terminal request dispatcher (ADR 0015): reads requests from `AppRequestFolder`
/// independently of menu state, deduplicates concurrent notifications, handles malformed files
/// without blocking valid ones, and reports answer-write failures explicitly.
@MainActor
public final class AppRequestDispatcher {
    private let folder: AppRequestFolder
    private let handler: @MainActor (AppRequest) async -> String?
    private let onUnreadable: @MainActor (UUID?) -> Void
    private let onAnswerWriteError: @MainActor (UUID, Error) -> Void

    private var pending: [AppRequest] = []
    private var seenIDs: Set<UUID> = []
    private(set) public var isHandling = false

    public init(
        folder: AppRequestFolder,
        onUnreadable: @escaping @MainActor (UUID?) -> Void = { _ in },
        onAnswerWriteError: @escaping @MainActor (UUID, Error) -> Void = { _, _ in },
        handler: @escaping @MainActor (AppRequest) async -> String?
    ) {
        self.folder = folder
        self.onUnreadable = onUnreadable
        self.onAnswerWriteError = onAnswerWriteError
        self.handler = handler
    }

    /// Takes all available requests from disk and drains them serially. Safe to call repeatedly
    /// from filesystem watchers without executing any request twice.
    public func drain() async {
        takeAvailable()
        guard !isHandling, !pending.isEmpty else { return }
        isHandling = true
        defer { isHandling = false }

        while !pending.isEmpty {
            let request = pending.removeFirst()
            let error: String?
            if request.version != AppRequest.currentVersion {
                error = "This Takku is a different version from the takku command: quit Takku and open it again."
            } else {
                error = await handler(request)
            }
            do {
                try folder.answer(request.id, AppRequestAnswer(error: error))
            } catch {
                onAnswerWriteError(request.id, error)
            }
            // Pick up any newly arrived requests before releasing the drain loop.
            takeAvailable()
        }
    }

    private func takeAvailable() {
        while let next = folder.takeNext() {
            switch next {
            case .success(let request):
                guard seenIDs.insert(request.id).inserted else { continue }
                pending.append(request)
            case .failure(let unreadable):
                onUnreadable(unreadable.id)
                if let id = unreadable.id {
                    do {
                        try folder.answer(id, AppRequestAnswer(error: "Takku could not read the request: quit Takku and open it again."))
                    } catch {
                        onAnswerWriteError(id, error)
                    }
                }
            }
        }
    }
}
