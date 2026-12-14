import Foundation

/// Persistent settings. History itself is never persisted.
public final class SettingsStore {
    private let defaults: UserDefaults

    private enum Key {
        static let enabled = "enabled"
        static let maxEntries = "maxEntries"
        static let maxItemMB = "maxItemMB"
        static let maxTotalMB = "maxTotalMB"
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var isEnabled: Bool {
        get { defaults.object(forKey: Key.enabled) == nil ? true : defaults.bool(forKey: Key.enabled) }
        set { defaults.set(newValue, forKey: Key.enabled) }
    }

    /// Always within bounds, whatever is stored.
    public var limits: HistoryLimits {
        get {
            var l = HistoryLimits()
            if let v = defaults.object(forKey: Key.maxEntries) as? Int { l.maxEntries = v }
            if let v = defaults.object(forKey: Key.maxItemMB) as? Int { l.maxItemBytes = megabytes(v) }
            if let v = defaults.object(forKey: Key.maxTotalMB) as? Int { l.maxTotalBytes = megabytes(v) }
            return l.clamped()
        }
        set {
            let l = newValue.clamped()
            defaults.set(l.maxEntries, forKey: Key.maxEntries)
            defaults.set(l.maxItemBytes / HistoryLimits.megabyte, forKey: Key.maxItemMB)
            defaults.set(l.maxTotalBytes / HistoryLimits.megabyte, forKey: Key.maxTotalMB)
        }
    }

    private func megabytes(_ value: Int) -> Int {
        max(0, min(value, 1 << 20)) * HistoryLimits.megabyte
    }
}
