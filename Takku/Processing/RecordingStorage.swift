import Foundation
import TakkuCore

/// The audio kept in the Recording folders: how much there is, and deleting it when it expires
/// or when the user asks from Settings.
@MainActor
enum RecordingStorage {
    static let coordinator = RecordingStorageCoordinator()

    struct KeptRecording: Identifiable, Equatable {
        let id: UUID
        let title: String
        let retainedSince: Date
        let wouldExpireOnNextCleanup: Bool
        let hasAudio: Bool
    }

    struct ExpiringRecording: Identifiable, Equatable {
        let warning: Retention.ExpiryWarning
        let title: String
        var id: UUID { warning.takkuID }
    }

    /// Whether the Recording folder still has its audio (it is deleted after the retention days).
    static func hasAudio(_ directory: URL) -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.contains { $0.pathExtension == "m4a" }
    }

    /// Deletes recognized audio, caches, and Vault-verified local copies (Transcript and Screenshots)
    /// of concluded Recordings older than `days` days (0: all concluded; `nil`: none).
    /// Manifests, unknown files, pending Meetings, kept Recordings (when `respectKeepList` is true),
    /// and unverified copies are always preserved.
    @discardableResult
    static func deleteAudio(
        olderThanDays days: Int?,
        keepIDs: Set<UUID> = [],
        respectKeepList: Bool = true
    ) -> RecordingCleanup.Result {
        let vault = Vault.configured
        var vaultTranscripts: [UUID: [URL]]?

        return RecordingCleanup.clean(
            recordingsDirectory: MeetingRecorder.recordingsDirectory,
            olderThanDays: days,
            now: Date(),
            keepIDs: keepIDs,
            respectKeepList: respectKeepList,
            vaultScreenshotsFolder: vault?.screenshotsFolder,
            hasVerifiedVaultTranscript: { takkuID, record in
                guard let vault else { return .success(false) }
                if vaultTranscripts == nil { vaultTranscripts = vault.transcriptsByTakkuID() }
                let matches = vaultTranscripts?[takkuID] ?? []
                if matches.count == 1 {
                    return .success(true)
                }
                if matches.count > 1 {
                    do {
                        return .success(try vault.findTranscript(takkuID: takkuID, expectedNote: record.noteURL) != nil)
                    } catch {
                        return .failure(error)
                    }
                }
                return .success(false)
            }
        )
    }

    static func isKept(_ takkuID: UUID) -> Bool {
        let folder = MeetingProcessor.directory(for: takkuID)
        return (try? ProcessingRecord.load(fromFolder: folder))?.isKeptFromExpiry ?? false
    }

    @discardableResult
    static func setKept(_ kept: Bool, for takkuID: UUID) -> Bool {
        let folder = MeetingProcessor.directory(for: takkuID)
        guard var record = try? ProcessingRecord.load(fromFolder: folder) else { return false }
        record.keepRecording = kept ? true : nil
        do {
            try record.save(inFolder: folder)
            return true
        } catch {
            return false
        }
    }

    static func retainedSince(for record: ProcessingRecord, in folder: URL) -> Date {
        record.importedAt
            ?? (try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate)
            ?? record.startedAt
    }

    static func wouldExpireIfUnkept(_ takkuID: UUID, days: Int?, now: Date = Date()) -> Bool {
        let folder = MeetingProcessor.directory(for: takkuID)
        guard let record = try? ProcessingRecord.load(fromFolder: folder) else { return false }
        return Retention.isExpired(retainedSince: retainedSince(for: record, in: folder), now: now, days: days)
    }

    private static func displayTitle(for record: ProcessingRecord) -> String {
        record.noteURL?.deletingPathExtension().lastPathComponent
            ?? record.noteTitle
            ?? record.startedAt.formatted(date: .abbreviated, time: .shortened)
    }

    /// All Recordings explicitly kept from automatic expiration, even if older than the 5 recent ones.
    static func keptRecordings(days: Int?, now: Date = Date()) -> [KeptRecording] {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: MeetingRecorder.recordingsDirectory, includingPropertiesForKeys: [.isDirectoryKey]
        )) ?? []
        var kept: [KeptRecording] = []
        for folder in folders {
            guard let id = UUID(uuidString: folder.lastPathComponent),
                  let record = try? ProcessingRecord.load(fromFolder: folder),
                  record.takkuID == id,
                  record.isKeptFromExpiry
            else { continue }
            let since = retainedSince(for: record, in: folder)
            kept.append(KeptRecording(
                id: id,
                title: displayTitle(for: record),
                retainedSince: since,
                wouldExpireOnNextCleanup: Retention.isExpired(retainedSince: since, now: now, days: days),
                hasAudio: hasAudio(folder)
            ))
        }
        return kept.sorted { $0.retainedSince > $1.retainedSince }
    }

    /// Failed Recordings approaching expiration, distinguishing missing Transcript from failed Summary.
    static func expiringFailedRecordings(
        days: Int?,
        now: Date = Date(),
        warnedIDs: Set<UUID> = []
    ) -> (allAtRisk: [ExpiringRecording], newlyWarned: [ExpiringRecording]) {
        guard let days, days > 0 else { return ([], []) }
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: MeetingRecorder.recordingsDirectory, includingPropertiesForKeys: [.isDirectoryKey]
        )) ?? []
        let vault = Vault.configured
        var vaultTranscripts: [UUID: [URL]]?
        var titlesByID: [UUID: String] = [:]
        var candidates: [Retention.FailedCandidate] = []

        for folder in folders {
            guard let id = UUID(uuidString: folder.lastPathComponent),
                  let record = try? ProcessingRecord.load(fromFolder: folder),
                  record.takkuID == id,
                  case .failed = record.status
            else { continue }
            let audioPresent = hasAudio(folder)
            guard audioPresent else { continue }
            let localTranscript = folder.appending(path: Transcript.recordingCopyFileName)
            var transcriptPresent = FileManager.default.fileExists(atPath: localTranscript.path(percentEncoded: false))
            if !transcriptPresent, let vault {
                if vaultTranscripts == nil { vaultTranscripts = vault.transcriptsByTakkuID() }
                transcriptPresent = !(vaultTranscripts?[id] ?? []).isEmpty
            }
            titlesByID[id] = displayTitle(for: record)
            candidates.append(Retention.FailedCandidate(
                takkuID: id,
                retainedSince: retainedSince(for: record, in: folder),
                status: record.status,
                hasAudio: audioPresent,
                hasTranscript: transcriptPresent,
                isKept: record.isKeptFromExpiry
            ))
        }

        let evaluated = Retention.expiringFailed(candidates, now: now, days: days, warnedIDs: warnedIDs)
        let allAtRisk = evaluated.allAtRisk.map { ExpiringRecording(warning: $0, title: titlesByID[$0.takkuID] ?? String(localized: "Meeting")) }
        let newlyWarned = evaluated.newlyWarned.map { ExpiringRecording(warning: $0, title: titlesByID[$0.takkuID] ?? String(localized: "Meeting")) }
        return (allAtRisk, newlyWarned)
    }

    /// Runs cleanup off the main thread via the serialized coordinator. Returns `nil` if another
    /// cleanup is already running.
    static func deleteAudioAsync(
        olderThanDays days: Int?,
        activeProtectedIDs: Set<UUID> = [],
        respectKeepList: Bool = true
    ) async -> RecordingCleanup.Result? {
        let recordingsDirectory = MeetingRecorder.recordingsDirectory
        let vault = Vault.configured
        let vaultScreenshotsFolder = vault?.screenshotsFolder

        return await coordinator.clean(
            recordingsDirectory: recordingsDirectory,
            olderThanDays: days,
            now: Date(),
            activeProtectedIDs: activeProtectedIDs,
            respectKeepList: respectKeepList,
            vaultScreenshotsFolder: vaultScreenshotsFolder,
            hasVerifiedVaultTranscript: { takkuID, record in
                guard let vault else { return .success(false) }
                let matches = vault.transcriptsByTakkuID()[takkuID] ?? []
                if matches.count == 1 {
                    return .success(true)
                }
                if matches.count > 1 {
                    do {
                        return .success(try vault.findTranscript(takkuID: takkuID, expectedNote: record.noteURL) != nil)
                    } catch {
                        return .failure(error)
                    }
                }
                return .success(false)
            }
        )
    }

    /// Computes total audio bytes off the main thread, distinguishing zero bytes from partial errors.
    static func audioSizeAsync() async -> RecordingStorageCoordinator.SizeState {
        await coordinator.audioSize(in: MeetingRecorder.recordingsDirectory)
    }

    /// Bytes of audio kept, shown in Settings.
    static func audioSize() -> Int64 {
        let enumerator = FileManager.default.enumerator(
            at: MeetingRecorder.recordingsDirectory, includingPropertiesForKeys: [.fileSizeKey]
        )
        var total: Int64 = 0
        while let file = enumerator?.nextObject() as? URL {
            if file.pathExtension == "m4a" {
                total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        return total
    }
}
