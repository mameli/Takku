import Foundation

/// Serialized background coordinator for Recording storage size calculations and cleanup.
/// Keeps filesystem traversal off the main thread, prevents overlapping cleanups, and
/// distinguishes zero bytes from partial read errors.
public actor RecordingStorageCoordinator {
    public enum SizeState: Equatable, Sendable {
        case calculating
        case loaded(Int64)
        case partial(bytes: Int64, errors: [String])
        case failed(String)

        public var bytes: Int64? {
            switch self {
            case .loaded(let bytes), .partial(let bytes, _): bytes
            case .calculating, .failed: nil
            }
        }
    }

    private var isCleaning = false

    public init() {}

    /// Computes total audio bytes in `recordingsDirectory`, reporting any unreadable directories/files
    /// instead of silently producing a misleading zero or partial total.
    public func audioSize(in recordingsDirectory: URL) -> SizeState {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: recordingsDirectory.path(percentEncoded: false)) else {
            return .loaded(0)
        }
        let folders: [URL]
        do {
            folders = try fileManager.contentsOfDirectory(at: recordingsDirectory, includingPropertiesForKeys: [.isDirectoryKey])
        } catch {
            return .failed("Could not read Recordings folder: \(error.localizedDescription)")
        }

        var total: Int64 = 0
        var errors: [String] = []

        for folder in folders {
            let isDir = (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDir else { continue }
            let files: [URL]
            do {
                files = try fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
            } catch {
                errors.append("Could not read \(folder.lastPathComponent): \(error.localizedDescription)")
                continue
            }
            for file in files where file.pathExtension.lowercased() == "m4a" {
                do {
                    let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    total += Int64(size)
                } catch {
                    errors.append("Could not measure \(file.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }

        if errors.isEmpty {
            return .loaded(total)
        }
        return .partial(bytes: total, errors: errors)
    }

    /// Runs cleanup off the main thread, preventing overlapping runs. Returns `nil` if another
    /// cleanup is already in progress.
    public func clean(
        recordingsDirectory: URL,
        olderThanDays days: Int?,
        now: Date = Date(),
        activeProtectedIDs: Set<UUID> = [],
        respectKeepList: Bool = true,
        vaultScreenshotsFolder: URL?,
        hasVerifiedVaultTranscript: @Sendable (UUID, ProcessingRecord) -> Swift.Result<Bool, Error>
    ) -> RecordingCleanup.Result? {
        guard !isCleaning else { return nil }
        isCleaning = true
        defer { isCleaning = false }

        return RecordingCleanup.clean(
            recordingsDirectory: recordingsDirectory,
            olderThanDays: days,
            now: now,
            keepIDs: activeProtectedIDs,
            respectKeepList: respectKeepList,
            vaultScreenshotsFolder: vaultScreenshotsFolder,
            hasVerifiedVaultTranscript: hasVerifiedVaultTranscript
        )
    }
}
