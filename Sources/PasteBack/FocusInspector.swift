import AppKit
import ApplicationServices
import PasteBackCore

/// Identity of an accessibility element (never its content).
struct ElementID: Hashable {
    let element: AXUIElement
    static func == (a: ElementID, b: ElementID) -> Bool { CFEqual(a.element, b.element) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }
}

/// Answers "is the focus in an editable text control, and which one?" (design
/// D6, D7, 6.5). It reads the control's role, subrole, whether its value is
/// settable, and DOM class names. It never reads the control's value.
final class FocusInspector: @unchecked Sendable {
    private static let textRoles: Set<String> = ["AXTextArea", "AXTextField"]
    private static let queryTimeout: Float = 0.1
    private static let ancestorDepth = 5

    private let queue: DispatchQueue
    private var observer: AXObserver?
    private var observedPID: pid_t = 0

    /// The focused element as of the last focus-change notification.
    private(set) var cachedElement: AXUIElement?

    init(queue: DispatchQueue) { self.queue = queue }

    // MARK: - App activation (session queue)

    /// Called when an app becomes frontmost: asks Chromium/Electron apps to
    /// expose accessibility, starts watching focus changes, primes the cache.
    func appActivated(pid: pid_t) {
        guard pid != ProcessInfo.processInfo.processIdentifier else {
            cachedElement = nil
            return
        }
        activateAccessibility(pid: pid)
        watchFocus(pid: pid)
        cachedElement = focusedElement(pid: pid)
    }

    private func activateAccessibility(pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.queryTimeout)
        // The documented Electron switch. Native apps reject it; that is fine.
        let manual = AXUIElementSetAttributeValue(app, AccessibilitySwitch.manual as CFString, kCFBooleanTrue)
        // Fallback for Chromium apps that are not Electron (Microsoft Teams):
        // only when the app still reports no focused element at all. The app
        // may answer with an error and switch accessibility on regardless.
        if AccessibilitySwitch.needsEnhancedFallback(manualAccepted: manual == .success,
                                                     reportsFocusedElement: focusedElement(pid: pid) != nil) {
            AXUIElementSetAttributeValue(app, AccessibilitySwitch.enhanced as CFString, kCFBooleanTrue)
        }
    }

    /// Stops watching focus changes (Enabled switched off).
    func stop() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            self.observer = nil
        }
        cachedElement = nil
    }

    private func watchFocus(pid: pid_t) {
        stop()
        observedPID = pid
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            let me = Unmanaged<FocusInspector>.fromOpaque(refcon).takeUnretainedValue()
            me.queue.async { me.cachedElement = me.focusedElement(pid: me.observedPID) }
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return }
        let app = AXUIElementCreateApplication(pid)
        let me = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(created, app, kAXFocusedUIElementChangedNotification as CFString, me)
        AXObserverAddNotification(created, app, kAXFocusedWindowChangedNotification as CFString, me)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
    }

    // MARK: - Queries (session queue)

    var cachedFocusID: AnyHashable? {
        cachedElement.map { AnyHashable(ElementID(element: $0)) }
    }

    func focusedControl(pid: pid_t, bundleID: String?) -> FocusAnswer {
        let answer = classify(pid: pid, bundleID: bundleID)
        if answer == .notText {
            // Chromium may have switched accessibility off again; ask anew.
            activateAccessibility(pid: pid)
        }
        return answer
    }

    private func classify(pid: pid_t, bundleID: String?) -> FocusAnswer {
        // One overall budget: each call below has its own 100 ms timeout, and
        // a hung app must not add them up.
        let deadline = Date().addingTimeInterval(TimeInterval(Self.queryTimeout))
        guard pid != 0, !TerminalRule.isTerminalApp(bundleID: bundleID),
              let element = focusedElement(pid: pid),
              let role = attribute(element, kAXRoleAttribute) as? String,
              Self.textRoles.contains(role) else { return .notText }
        if attribute(element, kAXSubroleAttribute) as? String == (kAXSecureTextFieldSubrole as String) {
            return .notText
        }
        // Read-only fields report their value as not settable.
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success,
              settable.boolValue, Date() < deadline else { return .notText }
        guard let lists = classLists(from: element, deadline: deadline),
              !TerminalRule.isEmbeddedTerminal(classLists: lists) else { return .notText }
        return .textControl(id: AnyHashable(ElementID(element: element)))
    }

    private func focusedElement(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.queryTimeout)
        guard let value = attribute(app, kAXFocusedUIElementAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, Self.queryTimeout)
        return element
    }

    /// DOM class lists of the element and its nearest ancestors. Only web
    /// content has them; native controls return nothing after one call.
    /// Returns nil when the deadline passes before the walk is complete.
    private func classLists(from element: AXUIElement, deadline: Date) -> [[String]]? {
        guard let own = attribute(element, "AXDOMClassList") as? [String] else { return [] }
        var lists = [own]
        var current = element
        for _ in 0..<Self.ancestorDepth {
            guard Date() < deadline else { return nil }
            guard let parent = attribute(current, kAXParentAttribute),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            current = parent as! AXUIElement
            AXUIElementSetMessagingTimeout(current, Self.queryTimeout)
            if let classes = attribute(current, "AXDOMClassList") as? [String] { lists.append(classes) }
        }
        return lists
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
