import Foundation

/// Safe cleanup of local Recording folders: removes only recognized audio, transcription caches,
/// and local copies whose verified copy exists in the Vault. Manifests, unknown files, pending
/// Meetings, and unverified Transcripts or Screenshots are never deleted.
public enum RecordingCleanup {
    /// Diarization cache written in the Recording folder.
    public static let speakersCacheFileName = "speakers.json"

    public struct Result: Sendable, Equatable {
        public let freedBytes: Int64
        public let deletedFiles: Int
        public let problems: [String]

        public init(freedBytes: Int64 = 0, deletedFiles: Int = 0, problems: [String] = []) {
            self.freedBytes = freedBytes
            self.deletedFiles = deletedFiles
            self.problems = problems
        }
    }

    /// Cleans concluded Recordings older than `days` days (`0`: all concluded; `nil`: none).
    /// - Parameters:
    ///   - recordingsDirectory: Root folder containing `<takkuID>` folders.
    ///   - days: Retention period in days (`nil` keeps everything, `0` cleans all concluded).
    ///   - now: Reference time for expiration.
    ///   - keepIDs: Recordings explicitly excluded from automatic expiration (ignored when `days == 0` if `respectKeepList` is false).
    ///   - respectKeepList: When `true`, Recordings in `keepIDs` are skipped.
    ///   - vaultScreenshotsFolder: The Vault's `Screenshots` folder, or `nil` when no Vault is configured.
    ///   - hasVerifiedVaultTranscript: Returns `.success(true)` only when a unique verified Transcript exists in the Vault.
    public static func clean(
        recordingsDirectory: URL,
        olderThanDays days: Int?,
        now: Date = Date(),
        keepIDs: Set<UUID> = [],
        respectKeepList: Bool = true,
        vaultScreenshotsFolder: URL?,
        hasVerifiedVaultTranscript: (UUID, ProcessingRecord) -> Swift.Result<Bool, Error>
    ) -> Result {
        guard let days else { return Result() }
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: recordingsDirectory.path(percentEncoded: false)) else {
            return Result()
        }

        var problems: [String] = []
        let folders: [URL]
        do {
            folders = try fileManager.contentsOfDirectory(at: recordingsDirectory, includingPropertiesForKeys: [.isDirectoryKey])
        } catch {
            return Result(problems: ["Could not read Recordings folder: \(error.localizedDescription)"])
        }

        var recordsByID: [UUID: ProcessingRecord] = [:]
        var filesByID: [UUID: [URL]] = [:]
        var items: [Retention.Item] = []

        for folder in folders {
            guard let takkuID = UUID(uuidString: folder.lastPathComponent) else { continue }
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }

            let files: [URL]
            do {
                files = try fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey])
            } catch {
                problems.append("Could not read Recording folder \(folder.lastPathComponent): \(error.localizedDescription) Audio kept.")
                continue
            }

            // Skip folders that have no recognized deletable files left.
            guard files.contains(where: isCleanupCandidate) else { continue }

            do {
                let record = try ProcessingRecord.load(fromFolder: folder)
                guard record.takkuID == takkuID else {
                    problems.append("Processing state belongs to another Meeting in \(folder.lastPathComponent). Audio kept.")
                    continue
                }
                if respectKeepList && (record.isKeptFromExpiry || keepIDs.contains(takkuID)) { continue }
                let retainedSince = record.importedAt
                    ?? (try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate)
                    ?? record.startedAt
                recordsByID[takkuID] = record
                filesByID[takkuID] = files
                items.append(Retention.Item(
                    takkuID: takkuID, startedAt: retainedSince, status: record.status,
                    isKept: respectKeepList && (record.isKeptFromExpiry || keepIDs.contains(takkuID))
                ))
            } catch {
                let manifest = folder.appending(path: ProcessingRecord.fileName)
                if fileManager.fileExists(atPath: manifest.path(percentEncoded: false)) {
                    problems.append("Processing state is unreadable in \(folder.lastPathComponent): \(error.localizedDescription) Audio kept.")
                } else {
                    problems.append("Processing state is missing in \(folder.lastPathComponent). Audio kept.")
                }
            }
        }

        let targetIDs: [UUID]
        if days == 0 {
            targetIDs = items.filter { !$0.status.isPending }.map(\.takkuID)
        } else {
            targetIDs = Retention.expired(items, now: now, days: days)
        }

        var freedBytes: Int64 = 0
        var deletedFiles = 0

        func removeFile(_ url: URL) {
            let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            do {
                try fileManager.removeItem(at: url)
                freedBytes += size
                deletedFiles += 1
            } catch {
                problems.append("Could not delete \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        for takkuID in targetIDs {
            let folder = recordingsDirectory.appending(path: takkuID.uuidString, directoryHint: .isDirectory)
            guard let record = recordsByID[takkuID] else { continue }

            do {
                let recording = try Recording.load(fromFolder: folder)
                guard recording.meetingID == takkuID else {
                    problems.append("Recording manifest belongs to another Meeting in \(folder.lastPathComponent). Audio kept.")
                    continue
                }
            } catch {
                problems.append("Recording manifest is unreadable in \(folder.lastPathComponent): \(error.localizedDescription) Audio kept.")
                continue
            }

            for file in filesByID[takkuID] ?? [] {
                let name = file.lastPathComponent
                let isDir = (try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false

                if !isDir && isAudioOrCache(file) {
                    removeFile(file)
                } else if !isDir && name == Transcript.recordingCopyFileName {
                    switch hasVerifiedVaultTranscript(takkuID, record) {
                    case .success(true):
                        removeFile(file)
                    case .success(false):
                        break
                    case .failure(let error):
                        problems.append(error.localizedDescription)
                    }
                } else if isDir && name == Screenshot.folderName {
                    cleanScreenshotsFolder(
                        file,
                        vaultScreenshotsFolder: vaultScreenshotsFolder,
                        removeFile: removeFile,
                        problems: &problems
                    )
                }
                // Everything else (manifests, marks.json, unknown files/folders) is preserved.
            }
        }

        return Result(freedBytes: freedBytes, deletedFiles: deletedFiles, problems: problems)
    }

    private static func isAudioOrCache(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        return url.pathExtension.lowercased() == "m4a"
            || name.hasSuffix(".m4a.json")
            || name == speakersCacheFileName
    }

    private static func isCleanupCandidate(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        if isDir {
            return name == Screenshot.folderName
        }
        return isAudioOrCache(url) || name == Transcript.recordingCopyFileName
    }

    private static func cleanScreenshotsFolder(
        _ folder: URL,
        vaultScreenshotsFolder: URL?,
        removeFile: (URL) -> Void,
        problems: inout [String]
    ) {
        let fileManager = FileManager.default
        let entries: [URL]
        do {
            entries = try fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey])
        } catch {
            problems.append("Could not read screenshots folder in \(folder.deletingLastPathComponent().lastPathComponent): \(error.localizedDescription)")
            return
        }

        if let vaultScreenshotsFolder {
            for entry in entries {
                let isDir = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                guard !isDir, Screenshot(fileName: entry.lastPathComponent) != nil else { continue }
                let vaultCopy = vaultScreenshotsFolder.appending(path: entry.lastPathComponent)
                switch verifyIdenticalCopy(local: entry, vaultCopy: vaultCopy) {
                case .success(true):
                    removeFile(entry)
                case .success(false):
                    break
                case .failure(let error):
                    problems.append("Could not verify screenshot \(entry.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }

        // Remove the screenshots directory only when it is completely empty.
        do {
            let remaining = try fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            if remaining.isEmpty {
                try fileManager.removeItem(at: folder)
            }
        } catch {
            problems.append("Could not finish cleaning screenshots folder: \(error.localizedDescription)")
        }
    }

    private static func verifyIdenticalCopy(local: URL, vaultCopy: URL) -> Swift.Result<Bool, Error> {
        guard FileManager.default.fileExists(atPath: vaultCopy.path(percentEncoded: false)) else {
            return .success(false)
        }
        do {
            let localSize = try local.resourceValues(forKeys: [.fileSizeKey]).fileSize
            let vaultSize = try vaultCopy.resourceValues(forKeys: [.fileSizeKey]).fileSize
            if let localSize, let vaultSize, localSize != vaultSize {
                return .success(false)
            }
            let localData = try Data(contentsOf: local, options: .mappedIfSafe)
            let vaultData = try Data(contentsOf: vaultCopy, options: .mappedIfSafe)
            return .success(localData == vaultData)
        } catch {
            return .failure(error)
        }
    }
}
