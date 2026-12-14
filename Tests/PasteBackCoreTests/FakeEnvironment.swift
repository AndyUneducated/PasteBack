import Foundation
@testable import PasteBackCore

final class FakeTimer: Cancellable {
    let due: Int
    let work: () -> Void
    var cancelled = false
    init(due: Int, work: @escaping () -> Void) { self.due = due; self.work = work }
    func cancel() { cancelled = true }
}

/// Scripted environment with a manual clock. `log` records every output in order.
final class FakeEnvironment: SessionEnvironment {
    var now = 0
    var timers: [FakeTimer] = []
    var log: [String] = []

    var commandIsPhysicallyDown = true
    var secureInputIsOn = false
    var frontmostAppID: Int32 = 100
    var ownAppID: Int32 = 1
    var inputEpoch = 0
    var cachedFocusID: AnyHashable? = AnyHashable("field")
    var focusAnswer: FocusAnswer = .textControl(id: AnyHashable("field"))
    var onFocusQuery: (() -> Void)?
    var onSnapshot: (() -> Void)?
    var clipboardChangeCount = 10
    var matchesNewest = true
    var snapshotOK = true
    var interceptorEnabled = false
    var hasSnapshot = false

    func focusedControl() -> FocusAnswer { onFocusQuery?(); return focusAnswer }
    func clipboardMatchesNewestEntry() -> Bool { matchesNewest }
    func takeSnapshot() -> Bool { onSnapshot?(); if snapshotOK { hasSnapshot = true; log.append("snapshot") }; return snapshotOK }
    func write(_ entry: ClipEntry) -> Int {
        clipboardChangeCount += 1
        log.append("write:\(entry.plainText)")
        return clipboardChangeCount
    }
    func restoreSnapshot() { hasSnapshot = false; clipboardChangeCount += 1; log.append("restore") }
    func discardSnapshot() { hasSnapshot = false }
    func postUndo() { log.append("undo@\(now)") }
    func postPaste() { log.append("paste@\(now)") }
    func setInterceptorEnabled(_ on: Bool) { interceptorEnabled = on }

    @discardableResult
    func after(milliseconds: Int, _ work: @escaping () -> Void) -> Cancellable {
        let t = FakeTimer(due: now + milliseconds, work: work)
        timers.append(t)
        return t
    }

    /// Advances the clock, firing due timers in order.
    func advance(_ ms: Int) {
        let target = now + ms
        while let next = timers.filter({ !$0.cancelled && $0.due <= target }).min(by: { $0.due < $1.due }) {
            timers.removeAll { $0 === next }
            now = max(now, next.due)
            next.work()
        }
        timers.removeAll { $0.cancelled }
        now = target
    }

    /// Outputs without timestamps, for order-only assertions.
    var actions: [String] { log.map { String($0.split(separator: "@")[0]) } }
}
