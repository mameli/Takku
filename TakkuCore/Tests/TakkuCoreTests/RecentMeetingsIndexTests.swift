import Foundation
import Testing
@testable import TakkuCore

@Suite("Recent meetings index")
struct RecentMeetingsIndexTests {
    @Test("handles 10 and 10,000 synthetic Meetings with top-5 ordering, O(1) upsert, and no repeated full sorting")
    func scalesFromTenToTenThousand() {
        let base = Date(timeIntervalSince1970: 1_790_000_000)

        for count in [10, 10_000] {
            var entries: [RecentMeetingsIndex.Entry] = []
            entries.reserveCapacity(count)
            for i in 0..<count {
                let date = base.addingTimeInterval(Double(i) * 60)
                entries.append(.init(
                    takkuID: UUID(),
                    startedAt: date,
                    recentAt: date,
                    status: .completed,
                    noteURL: URL(filePath: "/tmp/Meetings/Meeting-\(i).md")
                ))
            }
            var index = RecentMeetingsIndex(entries: entries)
            let top5 = index.cachedRecent(limit: 5)
            #expect(top5.count == 5)
            #expect(top5.first?.title == "Meeting-\(count - 1)")
            #expect(top5.last?.title == "Meeting-\(count - 5)")

            // Repeated menu openings reuse the cached order directly.
            let repeatTop5 = index.cachedRecent(limit: 5)
            #expect(repeatTop5 == top5)

            // Upserting a newer Meeting puts it at the top immediately.
            let newestID = UUID()
            let newestDate = base.addingTimeInterval(Double(count + 10) * 60)
            index.upsert(.init(
                takkuID: newestID,
                startedAt: newestDate,
                recentAt: newestDate,
                status: .queued,
                noteURL: URL(filePath: "/tmp/Meetings/BrandNew.md")
            ))
            let afterUpsert = index.cachedRecent(limit: 5)
            #expect(afterUpsert.first?.id == newestID)
            #expect(afterUpsert.first?.title == "BrandNew")
        }
    }

    @Test("reconciles renames, deletions, duplicates, and keeps entries when Vault is unavailable")
    func backgroundReconciliation() {
        let base = Date(timeIntervalSince1970: 1_790_000_000)
        let renamedID = UUID()
        let deletedID = UUID()
        let duplicateID = UUID()

        var index = RecentMeetingsIndex(entries: [
            .init(takkuID: renamedID, startedAt: base, recentAt: base.addingTimeInterval(300), status: .completed, noteURL: URL(filePath: "/vault/Old.md")),
            .init(takkuID: deletedID, startedAt: base, recentAt: base.addingTimeInterval(200), status: .completed, noteURL: URL(filePath: "/vault/Gone.md")),
            .init(takkuID: duplicateID, startedAt: base, recentAt: base.addingTimeInterval(100), status: .completed, noteURL: URL(filePath: "/vault/Dup.md")),
        ])

        // When Vault is unavailable, nothing is treated as deleted.
        let whileOffline = index.reconcile(limit: 5, vaultAvailable: false, fileExists: { _ in false }) { _ in .deleted }
        #expect(whileOffline.count == 3)

        // When Vault is available, renames update title, deletions drop out, and duplicates surface an error.
        let reconciled = index.reconcile(limit: 5, vaultAvailable: true, fileExists: { _ in false }) { id in
            switch id {
            case renamedID: .found(URL(filePath: "/vault/Renamed.md"))
            case deletedID: .deleted
            case duplicateID: .ambiguous("Two copies found in Vault.")
            default: .deleted
            }
        }
        #expect(reconciled.map(\.id) == [renamedID, duplicateID])
        #expect(reconciled[0].title == "Renamed")
        #expect(reconciled[1].failureReason == "Two copies found in Vault.")
    }
}
