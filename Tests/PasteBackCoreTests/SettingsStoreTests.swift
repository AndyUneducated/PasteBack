import Foundation
import Testing
@testable import PasteBackCore

@Suite struct SettingsStoreTests {
    func makeDefaults() -> UserDefaults {
        let name = "PasteBackTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test func defaultsWhenEmpty() {
        let s = SettingsStore(defaults: makeDefaults())
        #expect(s.isEnabled)
        #expect(s.limits == HistoryLimits())
    }

    @Test func roundTrips() {
        let d = makeDefaults()
        let s = SettingsStore(defaults: d)
        s.isEnabled = false
        s.limits = HistoryLimits(maxEntries: 50, maxItemBytes: 5 << 20, maxTotalBytes: 500 << 20)
        let again = SettingsStore(defaults: d)
        #expect(!again.isEnabled)
        #expect(again.limits == HistoryLimits(maxEntries: 50, maxItemBytes: 5 << 20, maxTotalBytes: 500 << 20))
    }

    @Test func clampsStoredGarbage() {
        let d = makeDefaults()
        d.set(100_000, forKey: "maxEntries")
        d.set(-3, forKey: "maxItemMB")
        d.set(7, forKey: "maxTotalMB")
        let s = SettingsStore(defaults: d)
        #expect(s.limits == HistoryLimits(maxEntries: 100, maxItemBytes: 1 << 20, maxTotalBytes: 50 << 20))
    }

    @Test func settingTotalBelowItemLowersItem() {
        let s = SettingsStore(defaults: makeDefaults())
        s.limits = HistoryLimits(maxEntries: 20, maxItemBytes: 100 << 20, maxTotalBytes: 50 << 20)
        #expect(s.limits.maxItemBytes == 50 << 20)
    }
}
