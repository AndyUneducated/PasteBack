import Testing
@testable import PasteBackCore

@Suite struct HistoryLimitsTests {
    @Test func defaultsMatchSpec() {
        let l = HistoryLimits()
        #expect(l.maxEntries == 20)
        #expect(l.maxItemBytes == 20 << 20)
        #expect(l.maxTotalBytes == 200 << 20)
    }

    @Test func clampsBelowAndAboveBounds() {
        let low = HistoryLimits(maxEntries: 1, maxItemBytes: 1, maxTotalBytes: 1).clamped()
        #expect(low.maxEntries == 5)
        #expect(low.maxItemBytes == 1 << 20)
        #expect(low.maxTotalBytes == 50 << 20)
        let high = HistoryLimits(maxEntries: 10_000, maxItemBytes: .max, maxTotalBytes: .max).clamped()
        #expect(high.maxEntries == 100)
        #expect(high.maxItemBytes == 100 << 20)
        #expect(high.maxTotalBytes == 1 << 30)
    }

    @Test func itemLimitLoweredToTotal() {
        let l = HistoryLimits(maxEntries: 20, maxItemBytes: 100 << 20, maxTotalBytes: 50 << 20).clamped()
        #expect(l.maxItemBytes == 50 << 20)
    }
}
