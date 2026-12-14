/// What the focused control turned out to be (design D6).
public enum FocusAnswer: Equatable {
    /// A whitelisted, editable text control. `id` identifies the element, not its content.
    case textControl(id: AnyHashable)
    case notText
}

public protocol Cancellable: AnyObject {
    func cancel()
}

/// Everything `PasteSession` needs from the outside world. The app target
/// provides the real implementation; tests provide a fake. All members are
/// called on the session queue.
public protocol SessionEnvironment: AnyObject {
    // System state
    var commandIsPhysicallyDown: Bool { get }
    var secureInputIsOn: Bool { get }
    var frontmostAppID: Int32 { get }
    var ownAppID: Int32 { get }
    /// Counter the event taps bump, on their own thread, for every user input
    /// that is not a qualifying Cmd+V. Lets the session notice input that
    /// arrived while one of its checks was still running.
    var inputEpoch: Int { get }

    // Focus (control type and identity only, never content)
    /// The focused element as of the last focus-change notification, if any.
    var cachedFocusID: AnyHashable? { get }
    func focusedControl() -> FocusAnswer

    // Clipboard
    var clipboardChangeCount: Int { get }
    /// Records the current clipboard if the poll has not seen it yet, then says
    /// whether it is non-empty, holds no files, and is the newest history entry.
    func clipboardMatchesNewestEntry() -> Bool
    /// Copies everything on the clipboard so it can be restored. False when the
    /// time or size budget is exceeded.
    func takeSnapshot() -> Bool
    /// Writes an entry to the clipboard and returns the new change count.
    func write(_ entry: ClipEntry) -> Int
    /// Writes the snapshot back and releases it.
    func restoreSnapshot()
    func discardSnapshot()

    // Output
    func postUndo()
    func postPaste()
    func setInterceptorEnabled(_ on: Bool)

    // Time
    @discardableResult
    func after(milliseconds: Int, _ work: @escaping () -> Void) -> Cancellable
}

public struct SessionTimings: Sendable {
    public var undoToWrite = 60
    public var writeToPaste = 10
    public var stepGap = 40
    public var restoreDelay = 300
    public var expiry = 3000
    /// How long the interceptor has to report a press the observer saw.
    public var missedPressGrace = 30
    public init() {}
}
