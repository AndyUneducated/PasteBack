import AppKit
import ApplicationServices
import Carbon
import PasteBackCore

/// Owns every component and switches the whole thing on and off.
final class AppController {
    /// All session logic, clipboard access and focus queries run here.
    let queue = DispatchQueue(label: "PasteBack.session", qos: .userInteractive)

    let history: HistoryStore
    private let clipboard: SystemClipboard
    private let resolver = KeyResolver()
    private let focus: FocusInspector
    private let environment: LiveEnvironment
    private let session: PasteSession
    private let taps: EventTaps

    private var pollTimer: DispatchSourceTimer?
    private var observers: [NSObjectProtocol] = []
    private(set) var isRunning = false

    static let pollInterval: DispatchTimeInterval = .milliseconds(300)

    init(limits: HistoryLimits) {
        history = HistoryStore(limits: limits.clamped())
        clipboard = SystemClipboard(history: history)
        focus = FocusInspector(queue: queue)
        environment = LiveEnvironment(queue: queue, clipboard: clipboard, focus: focus,
                                      keys: KeyPoster(resolver: resolver))
        session = PasteSession(history: history, environment: environment)
        taps = EventTaps(queue: queue, resolver: resolver, session: session)
        environment.taps = taps
        if DebugLog.isEnabled { session.onEvent = { DebugLog.write($0) } }
    }

    /// Starts watching. Returns false when the Accessibility permission is missing.
    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }
        guard AXIsProcessTrusted(), taps.start() else { return false }
        isRunning = true
        resolver.refresh()

        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                               object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.frontmostChanged(to: app)
        })
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main) { [weak self] _ in self?.resolver.refresh() })
        frontmostChanged(to: NSWorkspace.shared.frontmostApplication)

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: Self.pollInterval, leeway: .milliseconds(50))
        timer.setEventHandler { [clipboard] in clipboard.poll() }
        timer.resume()
        pollTimer = timer
        queue.async { [clipboard] in clipboard.reseed() }
        DebugLog.write("started")
        return true
    }

    /// Stops watching and puts the clipboard back if a session changed it.
    func stop() {
        guard isRunning else { return }
        isRunning = false
        queue.sync { session.shutdown() }
        // A step that already sent its undo still completes; give it time.
        queue.sync {}
        Thread.sleep(forTimeInterval: 0.15)
        queue.sync { session.shutdown() }
        taps.stop()
        pollTimer?.cancel()
        pollTimer = nil
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        observers.removeAll()
        DebugLog.write("stopped")
    }

    func setLimits(_ limits: HistoryLimits) {
        queue.async { [history] in history.limits = limits.clamped() }
    }

    func clearHistory() {
        queue.async { [history, clipboard] in
            history.clear()
            clipboard.reseed()
        }
    }

    private func frontmostChanged(to app: NSRunningApplication?) {
        let pid = app?.processIdentifier ?? 0
        environment.frontmost.set((pid, app?.bundleIdentifier))
        queue.async { [session, focus] in
            session.appChanged()
            focus.appActivated(pid: pid)
        }
    }
}
