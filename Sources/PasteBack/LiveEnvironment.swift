import AppKit
import Carbon
import PasteBackCore

private final class WorkItemToken: Cancellable {
    let item: DispatchWorkItem
    init(_ item: DispatchWorkItem) { self.item = item }
    func cancel() { item.cancel() }
}

/// `SessionEnvironment` backed by the real system.
final class LiveEnvironment: SessionEnvironment {
    private let queue: DispatchQueue
    private let clipboard: SystemClipboard
    private let focus: FocusInspector
    private let keys: KeyPoster
    weak var taps: EventTaps?

    init(queue: DispatchQueue, clipboard: SystemClipboard, focus: FocusInspector, keys: KeyPoster) {
        self.queue = queue
        self.clipboard = clipboard
        self.focus = focus
        self.keys = keys
    }

    var commandIsPhysicallyDown: Bool {
        CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand)
    }
    var secureInputIsOn: Bool { IsSecureEventInputEnabled() }
    /// Read live, not from a notification: another app can come to the front
    /// without any key or mouse event, and the notification may lag behind.
    var frontmostAppID: Int32 { NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0 }
    var ownAppID: Int32 { ProcessInfo.processInfo.processIdentifier }
    var inputEpoch: Int { taps?.inputEpoch.get() ?? 0 }

    var cachedFocusID: AnyHashable? { focus.cachedFocusID }
    func focusedControl() -> FocusAnswer {
        let app = NSWorkspace.shared.frontmostApplication
        let started = Date()
        let answer = focus.focusedControl(pid: app?.processIdentifier ?? 0, bundleID: app?.bundleIdentifier)
        DebugLog.write("focus \(answer == .notText ? "notText" : "text") ms=\(Int(Date().timeIntervalSince(started) * 1000))")
        return answer
    }

    var clipboardChangeCount: Int { clipboard.changeCount }
    func clipboardMatchesNewestEntry() -> Bool { clipboard.matchesNewestEntry() }
    func takeSnapshot() -> Bool { clipboard.takeSnapshot() }
    func write(_ entry: ClipEntry) -> Int {
        DebugLog.write("write chars=\(entry.plainText.count)")
        return clipboard.write(entry)
    }
    func restoreSnapshot() { DebugLog.write("restore"); clipboard.restoreSnapshot() }
    func discardSnapshot() { clipboard.discardSnapshot() }

    func postUndo() { DebugLog.write("post undo"); keys.postUndo() }
    func postPaste() { DebugLog.write("post paste"); keys.postPaste() }
    func setInterceptorEnabled(_ on: Bool) { taps?.setInterceptorEnabled(on) }

    @discardableResult
    func after(milliseconds: Int, _ work: @escaping () -> Void) -> Cancellable {
        let item = DispatchWorkItem(block: work)
        queue.asyncAfter(deadline: .now() + .milliseconds(milliseconds), execute: item)
        return WorkItemToken(item)
    }
}
