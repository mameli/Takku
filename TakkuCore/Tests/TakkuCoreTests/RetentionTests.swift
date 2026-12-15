import Foundation
import Testing
import TakkuCore

@Suite("Recording retention")
struct RetentionTests {
    let now = Date(timeIntervalSince1970: 1_791_117_000)
    let day: TimeInterval = 86_400

    func item(_ daysAgo: Double, _ status: ProcessingRecord.Status) -> Retention.Item {
        Retention.Item(takkuID: UUID(), startedAt: now.addingTimeInterval(-daysAgo * day), status: status)
    }

    @Test("after 7 days Recordings that are processed or failed are deleted, never the ones still pending")
    func expired() {
        let oldCompleted = item(8, .completed)
        let oldFailed = item(10, .failed(reason: "401"))
        let recentCompleted = item(6.9, .completed)
        let oldQueued = item(9, .queued)
        let oldProcessing = item(9, .processing)
        let oldRecording = item(9, .recording)
        let oldRegenerating = item(9, .regenerating)

        let expired = Retention.expired(
            [oldCompleted, oldFailed, recentCompleted, oldQueued, oldProcessing, oldRecording, oldRegenerating],
            now: now
        )

        #expect(Set(expired) == [oldCompleted.takkuID, oldFailed.takkuID])
    }

    @Test("the number of retention days can be changed")
    func customDays() {
        let twoDaysOld = item(2, .completed)

        #expect(Retention.expired([twoDaysOld], now: now, days: 1) == [twoDaysOld.takkuID])
        #expect(Retention.expired([twoDaysOld], now: now, days: 3).isEmpty)
    }

    @Test("kept forever, no audio ever expires")
    func forever() {
        let yearOld = item(365, .completed)

        #expect(Retention.expired([yearOld], now: now, days: nil).isEmpty)
    }

    @Test("expiring failed recordings warn once without duplicates, distinguish phase, respect forever and recovery")
    func expiringFailedWarnings() {
        let missingTranscript = UUID()
        let failedSummary = UUID()
        let recovered = UUID()
        let freshImport = UUID()
        let keptFailed = UUID()

        let candidates: [Retention.FailedCandidate] = [
            // 6 days old out of 7 -> expires in 1 day (inside 2-day lead window)
            .init(takkuID: missingTranscript, retainedSince: now.addingTimeInterval(-6 * day), status: .failed(reason: "ASR error"), hasAudio: true, hasTranscript: false),
            .init(takkuID: failedSummary, retainedSince: now.addingTimeInterval(-5.5 * day), status: .failed(reason: "401"), hasAudio: true, hasTranscript: true),
            // Recovered -> must not warn
            .init(takkuID: recovered, retainedSince: now.addingTimeInterval(-6 * day), status: .completed, hasAudio: true, hasTranscript: true),
            // Dated recording imported 1 day ago -> 6 days left, outside lead window
            .init(takkuID: freshImport, retainedSince: now.addingTimeInterval(-1 * day), status: .failed(reason: "401"), hasAudio: true, hasTranscript: false),
            // Explicitly kept -> excluded from expiry warnings
            .init(takkuID: keptFailed, retainedSince: now.addingTimeInterval(-6 * day), status: .failed(reason: "401"), hasAudio: true, hasTranscript: false, isKept: true),
        ]

        let first = Retention.expiringFailed(candidates, now: now, days: 7, warnedIDs: [])
        #expect(first.allAtRisk.map(\.takkuID) == [missingTranscript, failedSummary])
        #expect(first.newlyWarned.map(\.takkuID) == [missingTranscript, failedSummary])
        #expect(first.allAtRisk[0].failedPhase == .transcription && first.allAtRisk[0].canReprocess && !first.allAtRisk[0].canRegenerate)
        #expect(first.allAtRisk[1].failedPhase == .summary && first.allAtRisk[1].canReprocess && first.allAtRisk[1].canRegenerate)
        // Expiry date is never extended (6 days ago + 7 days = +1 day from now)
        #expect(first.allAtRisk[0].expiresAt == now.addingTimeInterval(1 * day))

        // Second check with already-warned IDs produces no duplicate notifications while keeping allAtRisk consultable
        let second = Retention.expiringFailed(candidates, now: now, days: 7, warnedIDs: [missingTranscript, failedSummary])
        #expect(second.allAtRisk.count == 2)
        #expect(second.newlyWarned.isEmpty)

        // Forever retention produces no warnings
        let foreverResult = Retention.expiringFailed(candidates, now: now, days: nil)
        #expect(foreverResult.allAtRisk.isEmpty && foreverResult.newlyWarned.isEmpty)
    }

    @Test("kept recordings are excluded from automatic expiration and report if already past retention")
    func keptRecordingExclusion() {
        let keptOld = Retention.Item(takkuID: UUID(), startedAt: now.addingTimeInterval(-10 * day), status: .completed, isKept: true)
        let normalOld = Retention.Item(takkuID: UUID(), startedAt: now.addingTimeInterval(-10 * day), status: .completed, isKept: false)

        #expect(Retention.expired([keptOld, normalOld], now: now, days: 7) == [normalOld.takkuID])
        #expect(Retention.isExpired(retainedSince: keptOld.startedAt, now: now, days: 7))
        #expect(!Retention.isExpired(retainedSince: keptOld.startedAt, now: now, days: nil))
    }
}
