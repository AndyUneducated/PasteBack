import CoreGraphics
import Foundation
import PasteBackCore

/// The two event taps of design 6.2.
///
/// - The **observer** is listen-only: it cannot alter or delay events. It is
///   the only tap that handles the first Cmd+V of a Command hold.
/// - The **interceptor** can swallow key-downs. It is disabled except while a
///   session wants later presses.
///
/// The interceptor is created first and the observer last; with that order the
/// observer also sees the events the interceptor swallows (milestone 0).
/// Callbacks run on a dedicated thread and hand work to the session queue.
final class EventTaps: @unchecked Sendable {
    private let queue: DispatchQueue
    private let resolver: KeyResolver
    private let session: PasteSession

    private var observer: CFMachPort?
    private var interceptor: CFMachPort?
    private var runLoop: CFRunLoop?
    private let wantInterceptor = Locked(false)
    private var commandWasDown = false
    private var lastModifiers: CGEventFlags = []

    /// Bumped for every user input that is not a qualifying Cmd+V.
    let inputEpoch = Locked(0)

    private static let modifierMask: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]

    init(queue: DispatchQueue, resolver: KeyResolver, session: PasteSession) {
        self.queue = queue
        self.resolver = resolver
        self.session = session
    }

    /// Installs both taps. Returns false when the Accessibility permission is missing.
    func start() -> Bool {
        guard observer == nil else { return true }
        let ready = DispatchSemaphore(value: 0)
        var ok = false
        let thread = Thread { [self] in
            ok = createTaps()
            runLoop = CFRunLoopGetCurrent()
            ready.signal()
            if ok { CFRunLoopRun() }
        }
        thread.name = "PasteBack.EventTaps"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return ok
    }

    func stop() {
        for tap in [observer, interceptor] {
            if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        }
        observer = nil
        interceptor = nil
        if let runLoop { CFRunLoopStop(runLoop) }
        runLoop = nil
    }

    func setInterceptorEnabled(_ on: Bool) {
        wantInterceptor.set(on)
        if let interceptor { CGEvent.tapEnable(tap: interceptor, enable: on) }
    }

    // MARK: - Setup

    private func createTaps() -> Bool {
        let me = Unmanaged.passUnretained(self).toOpaque()
        let keyDown = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let observed = keyDown
            | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.otherMouseDown.rawValue)

        let interceptCallback: CGEventTapCallBack = { _, type, event, refcon in
            let me = Unmanaged<EventTaps>.fromOpaque(refcon!).takeUnretainedValue()
            return me.intercept(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        let observeCallback: CGEventTapCallBack = { _, type, event, refcon in
            Unmanaged<EventTaps>.fromOpaque(refcon!).takeUnretainedValue().observe(type, event)
            return Unmanaged.passUnretained(event)
        }
        guard let interceptor = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                                  options: .defaultTap, eventsOfInterest: keyDown,
                                                  callback: interceptCallback, userInfo: me),
              let observer = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                               options: .listenOnly, eventsOfInterest: observed,
                                               callback: observeCallback, userInfo: me) else { return false }
        self.interceptor = interceptor
        self.observer = observer
        for tap in [interceptor, observer] {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        }
        CGEvent.tapEnable(tap: interceptor, enable: false)
        CGEvent.tapEnable(tap: observer, enable: true)
        commandWasDown = CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand)
        return true
    }

    // MARK: - Callbacks (tap thread)

    /// True when the event is a V key-down with Command as the only modifier.
    private func isCommandV(_ event: CGEvent) -> Bool {
        guard let v = resolver.vKeyCode, resolver.canCycle else { return false }
        return event.getIntegerValueField(.keyboardEventKeycode) == Int64(v)
            && event.flags.intersection(Self.modifierMask) == .maskCommand
    }

    /// Interceptor callback. Returns true to swallow the event.
    private func intercept(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Disabling the tap ourselves also produces a "disabled" event.
            if type == .tapDisabledByTimeout, wantInterceptor.get(), let interceptor {
                CGEvent.tapEnable(tap: interceptor, enable: true)
                queue.async { self.session.tapDisabled() }
            }
            return false
        }
        guard type == .keyDown, !KeyPoster.isTagged(event), isCommandV(event) else { return false }
        let timestamp = event.timestamp
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            return queue.sync { session.autoRepeat() }
        }
        return queue.sync { session.interceptorPress(timestamp: timestamp) }
    }

    /// Observer callback. Listen-only: nothing done here can affect the event.
    private func observe(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let observer { CGEvent.tapEnable(tap: observer, enable: true) }
            queue.async { self.session.tapDisabled() }

        case .keyDown:
            if KeyPoster.isTagged(event) { return }
            if isCommandV(event) {
                if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
                let timestamp = event.timestamp
                queue.sync { session.observerPress(timestamp: timestamp) }
            } else {
                otherInput()
            }

        case .flagsChanged:
            let modifiers = event.flags.intersection(Self.modifierMask)
            let commandIsDown = modifiers.contains(.maskCommand)
            defer { commandWasDown = commandIsDown; lastModifiers = modifiers }
            if commandIsDown && !commandWasDown {
                queue.async { self.session.commandDown() }
            } else if !commandIsDown && commandWasDown {
                inputEpoch.mutate { $0 += 1 }
                queue.async { self.session.commandUp() }
            } else if modifiers != lastModifiers {
                otherInput()
            }

        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            otherInput()

        default:
            break
        }
    }

    private func otherInput() {
        inputEpoch.mutate { $0 += 1 }
        queue.async { self.session.otherInput() }
    }
}
