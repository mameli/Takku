import Foundation

/// Lightweight, rebuildable index of recent Meetings so the menu opens instantaneously without
/// scanning the Recordings folder or the Vault synchronously on the main thread.
public struct RecentMeetingsIndex: Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public let takkuID: UUID
        public var startedAt: Date
        public var recentAt: Date
        public var status: ProcessingRecord.Status
        public var noteURL: URL?
        public var noteTitle: String?

        public init(from record: ProcessingRecord) {
            self.takkuID = record.takkuID
            self.startedAt = record.startedAt
            self.recentAt = record.recentAt
            self.status = record.status
            self.noteURL = record.noteURL
            self.noteTitle = record.noteTitle
        }

        public init(
            takkuID: UUID,
            startedAt: Date,
            recentAt: Date,
            status: ProcessingRecord.Status,
            noteURL: URL? = nil,
            noteTitle: String? = nil
        ) {
            self.takkuID = takkuID
            self.startedAt = startedAt
            self.recentAt = recentAt
            self.status = status
            self.noteURL = noteURL
            self.noteTitle = noteTitle
        }
    }

    public struct ResolvedMeeting: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let title: String
        public let status: ProcessingRecord.Status
        public let failureReason: String?
        public let noteURL: URL?

        public init(id: UUID, title: String, status: ProcessingRecord.Status, failureReason: String?, noteURL: URL?) {
            self.id = id
            self.title = title
            self.status = status
            self.failureReason = failureReason
            self.noteURL = noteURL
        }
    }

    public enum VaultNoteLookup: Sendable {
        case found(URL)
        case deleted
        case ambiguous(String)
    }

    private var entriesByID: [UUID: Entry] = [:]
    /// Cached sorted IDs (newest first) so repeated top-N queries do zero sorting.
    private var sortedIDs: [UUID] = []
    private var isDirty = false

    public init(entries: [Entry] = []) {
        for entry in entries {
            entriesByID[entry.takkuID] = entry
        }
        isDirty = true
    }

    public var count: Int { entriesByID.count }

    /// Incremental O(1) update when a single Meeting changes state.
    public mutating func upsert(_ record: ProcessingRecord) {
        entriesByID[record.takkuID] = Entry(from: record)
        isDirty = true
    }

    public mutating func upsert(_ entry: Entry) {
        entriesByID[entry.takkuID] = entry
        isDirty = true
    }

    public mutating func noteMoved(takkuID: UUID, to url: URL) {
        guard var entry = entriesByID[takkuID] else { return }
        entry.noteURL = url
        entriesByID[takkuID] = entry
    }

    /// Rebuilds the index from `recordingsDirectory` (intended for background execution).
    public static func loadFromDisk(recordingsDirectory: URL) -> RecentMeetingsIndex {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: recordingsDirectory, includingPropertiesForKeys: nil
        )) ?? []
        var entries: [Entry] = []
        entries.reserveCapacity(folders.count)
        for folder in folders {
            guard let id = UUID(uuidString: folder.lastPathComponent),
                  let record = try? ProcessingRecord.load(fromFolder: folder),
                  record.takkuID == id
            else { continue }
            entries.append(Entry(from: record))
        }
        var index = RecentMeetingsIndex(entries: entries)
        index.ensureSorted()
        return index
    }

    /// Fast in-memory top-N snapshot with no filesystem or Vault scan.
    public mutating func cachedRecent(limit: Int = 5) -> [ResolvedMeeting] {
        ensureSorted()
        return sortedIDs.prefix(limit).compactMap { id in
            guard let entry = entriesByID[id] else { return nil }
            let title = Self.title(for: entry, noteURL: entry.noteURL)
            let failure: String? = if case .failed(let reason) = entry.status { reason } else { nil }
            return ResolvedMeeting(id: id, title: title, status: entry.status, failureReason: failure, noteURL: entry.noteURL)
        }
    }

    /// Background reconciliation against the Vault: handles renames, moves, deletions, and duplicates.
    /// When `vaultAvailable` is `false`, missing note paths are NOT treated as deleted.
    public mutating func reconcile(
        limit: Int = 5,
        vaultAvailable: Bool,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) },
        lookupMovedNote: (UUID) -> VaultNoteLookup
    ) -> [ResolvedMeeting] {
        ensureSorted()
        var resolved: [ResolvedMeeting] = []
        resolved.reserveCapacity(limit)

        for id in sortedIDs {
            if resolved.count >= limit { break }
            guard var entry = entriesByID[id] else { continue }
            var note = entry.noteURL
            var lookupProblem: String?

            if vaultAvailable, let expected = entry.noteURL, !entry.status.isPending, !fileExists(expected) {
                switch lookupMovedNote(id) {
                case .found(let moved):
                    note = moved
                    entry.noteURL = moved
                    entriesByID[id] = entry
                case .deleted:
                    continue
                case .ambiguous(let reason):
                    lookupProblem = reason
                }
            }

            let title = Self.title(for: entry, noteURL: note)
            let statusFailure: String? = if case .failed(let reason) = entry.status { reason } else { nil }
            resolved.append(ResolvedMeeting(
                id: id, title: title, status: entry.status,
                failureReason: lookupProblem ?? statusFailure, noteURL: note
            ))
        }
        return resolved
    }

    private mutating func ensureSorted() {
        guard isDirty else { return }
        sortedIDs = entriesByID.values
            .sorted { ($0.recentAt, $0.takkuID.uuidString) > ($1.recentAt, $1.takkuID.uuidString) }
            .map(\.takkuID)
        isDirty = false
    }

    private static func title(for entry: Entry, noteURL: URL?) -> String {
        noteURL?.deletingPathExtension().lastPathComponent
            ?? entry.noteTitle
            ?? entry.startedAt.formatted(date: .abbreviated, time: .shortened)
    }
}
