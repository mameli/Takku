import Foundation
import Testing
@testable import TakkuCore

@Suite("Track write health")
struct TrackWriteHealthTests {
    @Test("first write error per Track is reported once, other Track stays healthy, reset clears state for next Meeting")
    func firstErrorOnlyAndReset() {
        var health = TrackWriteHealth()

        let first = health.recordFailure(track: .me, reason: "No space left on device")
        #expect(first != nil)
        #expect(first?.track == .me)
        #expect(first?.remedy.contains("Free disk space") == true)

        // Repeated buffers on the same Track do not produce duplicate alerts.
        #expect(health.recordFailure(track: .me, reason: "No space left on device") == nil)
        #expect(health.hasFailure(for: .me))
        #expect(!health.hasFailure(for: .others))
        #expect(health.orderedFailures.count == 1)

        // The other Track can still fail independently if it hits an error later.
        let second = health.recordFailure(track: .others, reason: "Permission denied")
        #expect(second != nil)
        #expect(second?.track == .others)
        #expect(second?.remedy.contains("Me is still recording") == true)
        #expect(health.orderedFailures.map(\.track) == [.me, .others])

        // Starting a new Meeting resets health so errors never propagate.
        health.reset()
        #expect(health.isEmpty)
        #expect(!health.hasFailure(for: .me))
        #expect(!health.hasFailure(for: .others))
    }
}
