import Foundation

/// Safe, atomic, conflict-aware updater for Meeting notes on disk.
///
/// Resolves symlinks so the target file is updated in place (preserving the symlink),
/// preserves the file's creation date, detects concurrent Editor saves by comparing both
/// modification date and content, and writes atomically via a temporary file so an
/// interrupted write leaves the previous complete version intact.
public enum NoteFileUpdater {
    public enum UpdateError: LocalizedError, Equatable {
        case concurrentModification(String)

        public var errorDescription: String? {
            switch self {
            case .concurrentModification(let name):
                "Could not save \(name) because it kept being modified by another editor. Your edits were kept; retry once editing pauses."
            }
        }
    }

    public static func update(
        _ noteURL: URL,
        maxAttempts: Int = 3,
        beforeWriteHook: (() throws -> Void)? = nil,
        writeTemp: (Data, URL) throws -> Void = { data, url in try data.write(to: url, options: .atomic) },
        _ change: (inout MeetingNote) -> Void
    ) throws {
        let targetURL = noteURL.resolvingSymlinksInPath()
        let fileManager = FileManager.default

        for _ in 0..<max(1, maxAttempts) {
            let beforeValues = try targetURL.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey])
            let beforeModDate = beforeValues.contentModificationDate
            let originalCreationDate = beforeValues.creationDate
            let beforeContent = try String(contentsOf: targetURL, encoding: .utf8)

            var note = MeetingNote(content: beforeContent)
            change(&note)

            try beforeWriteHook?()

            // Re-check both modification date and exact content so fast same-second saves are caught.
            let currentModDate = try targetURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            let currentContent = try String(contentsOf: targetURL, encoding: .utf8)
            if currentModDate != beforeModDate || currentContent != beforeContent {
                continue
            }

            // Stage in a temporary file in the same directory so replaceItemAt is atomic on the same volume.
            let parentDir = targetURL.deletingLastPathComponent()
            let tempURL = parentDir.appending(path: ".\(targetURL.lastPathComponent).takku-\(UUID().uuidString).tmp")
            defer {
                if fileManager.fileExists(atPath: tempURL.path(percentEncoded: false)) {
                    try? fileManager.removeItem(at: tempURL)
                }
            }

            let data = Data(note.content.utf8)
            try writeTemp(data, tempURL)
            if let originalCreationDate {
                try? fileManager.setAttributes([.creationDate: originalCreationDate], ofItemAtPath: tempURL.path(percentEncoded: false))
            }

            // Final check right before swapping.
            let preSwapContent = try String(contentsOf: targetURL, encoding: .utf8)
            if preSwapContent != beforeContent {
                continue
            }

            _ = try fileManager.replaceItemAt(targetURL, withItemAt: tempURL, backupItemName: nil, options: [])
            if let originalCreationDate {
                try? fileManager.setAttributes([.creationDate: originalCreationDate], ofItemAtPath: targetURL.path(percentEncoded: false))
            }
            return
        }

        throw UpdateError.concurrentModification(noteURL.lastPathComponent)
    }
}
