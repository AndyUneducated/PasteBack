/// In-memory clipboard history, newest entry first. Not thread-safe: use it
/// from the session queue only.
public final class HistoryStore {
    public private(set) var entries: [ClipEntry] = []

    public var limits: HistoryLimits {
        didSet { trimIfAllowed() }
    }

    /// While true (during a paste session) trimming is postponed, so the
    /// entries a session is cycling through cannot disappear under it.
    public var trimmingDeferred = false {
        didSet { trimIfAllowed() }
    }

    public init(limits: HistoryLimits = .init()) {
        self.limits = limits
    }

    /// Records a copy. Returns false when the entry is rejected (blank text or
    /// larger than the per-item limit).
    @discardableResult
    public func record(_ entry: ClipEntry) -> Bool {
        guard !entry.isBlank, entry.byteSize <= limits.maxItemBytes else { return false }
        if let first = entries.first, first.plainText == entry.plainText { return true }
        entries.removeAll { $0.plainText == entry.plainText }
        entries.insert(entry, at: 0)
        trimIfAllowed()
        return true
    }

    public func clear() {
        entries.removeAll()
    }

    private func trimIfAllowed() {
        guard !trimmingDeferred else { return }
        if entries.count > limits.maxEntries {
            entries.removeLast(entries.count - limits.maxEntries)
        }
        var total = entries.reduce(0) { $0 + $1.byteSize }
        while total > limits.maxTotalBytes, let last = entries.popLast() {
            total -= last.byteSize
        }
    }
}
