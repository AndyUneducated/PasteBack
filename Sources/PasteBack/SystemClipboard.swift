import AppKit
import PasteBackCore

/// The system clipboard: change polling, recording into history, and the
/// snapshot / temporary write / restore cycle a session needs. Used from the
/// session queue only.
final class SystemClipboard {
    private let pasteboard = NSPasteboard.general
    private let history: HistoryStore

    /// Change count the poll has already handled.
    private var lastSeenChangeCount = -1
    /// Change count at which the clipboard content was the newest history entry.
    private var boundChangeCount = -1
    private var boundText: String?

    private var snapshot: [[NSPasteboard.PasteboardType: Data]]?
    private var snapshotWasBound = false

    static let snapshotBudgetSeconds = 0.05

    init(history: HistoryStore) { self.history = history }

    var changeCount: Int { pasteboard.changeCount }

    /// Forgets what was seen so the next poll records the current content.
    func reseed() {
        lastSeenChangeCount = -1
        boundChangeCount = -1
        boundText = nil
        poll()
    }

    /// Records the clipboard content if it changed since the last poll.
    func poll() {
        let count = pasteboard.changeCount
        guard count != lastSeenChangeCount else { return }
        lastSeenChangeCount = count
        guard let entry = currentEntry(), history.record(entry) else {
            DebugLog.write("copy not recorded")
            return
        }
        boundChangeCount = count
        boundText = entry.plainText
        DebugLog.write("copy recorded chars=\(entry.plainText.count) entries=\(history.entries.count)")
    }

    func matchesNewestEntry() -> Bool {
        poll()
        return boundText != nil
            && pasteboard.changeCount == boundChangeCount
            && history.entries.first?.plainText == boundText
    }

    private func currentEntry() -> ClipEntry? {
        guard let item = pasteboard.pasteboardItems?.first else { return nil }
        let types = (pasteboard.types ?? []).map(\.rawValue)
        return ClipboardFilter.entry(types: types, plainText: item.string(forType: .string)) { type in
            item.data(forType: NSPasteboard.PasteboardType(type))
        }
    }

    // MARK: - Session support

    /// Copies every item and type so the clipboard can be put back exactly.
    /// Fails, leaving nothing behind, when that takes too long or is too large.
    func takeSnapshot() -> Bool {
        let started = Date()
        var total = 0
        var items: [[NSPasteboard.PasteboardType: Data]] = []
        for item in pasteboard.pasteboardItems ?? [] {
            var copy: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                guard let data = item.data(forType: type) else { continue }
                copy[type] = data
                total += data.count
                if total > history.limits.maxTotalBytes
                    || Date().timeIntervalSince(started) > Self.snapshotBudgetSeconds {
                    DebugLog.write("snapshot over budget bytes=\(total)")
                    return false
                }
            }
            items.append(copy)
        }
        snapshot = items
        snapshotWasBound = pasteboard.changeCount == boundChangeCount
        return true
    }

    /// Puts an entry on the clipboard, marked transient so other clipboard
    /// managers ignore it. Not recorded in history.
    func write(_ entry: ClipEntry) -> Int {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(entry.plainText, forType: .string)
        for (type, data) in entry.richReps {
            item.setData(data, forType: NSPasteboard.PasteboardType(type))
        }
        item.setData(Data(), forType: NSPasteboard.PasteboardType(ClipboardFilter.transientMarker))
        pasteboard.writeObjects([item])
        lastSeenChangeCount = pasteboard.changeCount
        return lastSeenChangeCount
    }

    func restoreSnapshot() {
        guard let snapshot else { return }
        pasteboard.clearContents()
        let items = snapshot.map { reps -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in reps { item.setData(data, forType: type) }
            return item
        }
        pasteboard.writeObjects(items)
        lastSeenChangeCount = pasteboard.changeCount
        if snapshotWasBound { boundChangeCount = lastSeenChangeCount }
        self.snapshot = nil
    }

    func discardSnapshot() { snapshot = nil }
}
