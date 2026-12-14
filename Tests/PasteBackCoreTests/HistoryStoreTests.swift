import Foundation
import Testing
@testable import PasteBackCore

@Suite struct HistoryStoreTests {
    func texts(_ s: HistoryStore) -> [String] { s.entries.map(\.plainText) }

    @Test func recordsNewestFirst() {
        let s = HistoryStore()
        #expect(s.record(ClipEntry(plainText: "A")))
        #expect(s.record(ClipEntry(plainText: "B")))
        #expect(texts(s) == ["B", "A"])
    }

    @Test func blankTextNotRecorded() {
        let s = HistoryStore()
        #expect(!s.record(ClipEntry(plainText: "")))
        #expect(!s.record(ClipEntry(plainText: "  \n\t ")))
        #expect(s.entries.isEmpty)
    }

    @Test func oversizeNotRecorded() {
        let s = HistoryStore(limits: HistoryLimits(maxItemBytes: 1 << 20))
        let big = ClipEntry(plainText: "x", richReps: ["public.rtf": Data(count: (1 << 20) + 1)])
        #expect(!s.record(big))
        #expect(s.entries.isEmpty)
    }

    @Test func duplicateOfNewestIgnored() {
        let s = HistoryStore()
        s.record(ClipEntry(plainText: "A"))
        #expect(s.record(ClipEntry(plainText: "A")))
        #expect(texts(s) == ["A"])
    }

    @Test func duplicateOfOlderMovesToFront() {
        let s = HistoryStore()
        for t in ["A", "B", "C"] { s.record(ClipEntry(plainText: t)) }
        s.record(ClipEntry(plainText: "A", richReps: ["public.html": Data([1])]))
        #expect(texts(s) == ["A", "C", "B"])
        #expect(s.entries[0].richReps["public.html"] == Data([1]))
    }

    @Test func trimsToEntryCount() {
        let s = HistoryStore(limits: HistoryLimits(maxEntries: 5))
        for i in 1...7 { s.record(ClipEntry(plainText: "\(i)")) }
        #expect(texts(s) == ["7", "6", "5", "4", "3"])
    }

    @Test func trimsToTotalBytes() {
        let s = HistoryStore(limits: HistoryLimits(maxItemBytes: 30 << 20, maxTotalBytes: 50 << 20))
        for t in ["A", "B", "C"] {
            s.record(ClipEntry(plainText: t, richReps: ["public.rtf": Data(count: 20 << 20)]))
        }
        #expect(texts(s) == ["C", "B"])
    }

    @Test func loweringLimitTrimsImmediately() {
        let s = HistoryStore()
        for i in 1...10 { s.record(ClipEntry(plainText: "\(i)")) }
        s.limits = HistoryLimits(maxEntries: 5)
        #expect(s.entries.count == 5)
        #expect(s.entries.first?.plainText == "10")
    }

    @Test func trimDeferredDuringSession() {
        let s = HistoryStore()
        for i in 1...10 { s.record(ClipEntry(plainText: "\(i)")) }
        s.trimmingDeferred = true
        s.limits = HistoryLimits(maxEntries: 5)
        #expect(s.entries.count == 10)
        s.trimmingDeferred = false
        #expect(s.entries.count == 5)
    }

    @Test func clearEmpties() {
        let s = HistoryStore()
        s.record(ClipEntry(plainText: "A"))
        s.clear()
        #expect(s.entries.isEmpty)
    }
}
