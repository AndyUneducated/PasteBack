/// The paste-session state machine (design sections 6.2–6.7).
///
/// A session starts when the observer tap sees the first Cmd+V of a Command
/// hold. That press is native and the session does nothing for it. Each later
/// Cmd+V in the same hold is swallowed by the interceptor tap and, if every
/// check D1–D9 passes, replaced by "undo, put the older entry on the clipboard,
/// paste".
///
/// Not thread-safe: every method, and every `after` callback, must run on the
/// one session queue.
public final class PasteSession {
    public enum State: Equatable {
        /// No session. Presses are native.
        case idle
        /// A session is running and may still replace.
        case active
        /// The session gave up before replacing anything. Presses are native.
        case passive
        /// The session gave up after replacing something. Presses are swallowed
        /// and dropped, because a native paste would insert the older entry again.
        case frozen
    }

    public private(set) var state: State = .idle {
        didSet { if state != oldValue { onEvent?("state \(oldValue) -> \(state)") } }
    }

    /// Diagnostic hook: state changes and steps, never clipboard content.
    public var onEvent: ((String) -> Void)?

    private let history: HistoryStore
    private let env: SessionEnvironment
    private let timings: SessionTimings

    // Hold
    private var holdConsumed = false          // at most one session per Command hold

    // Session
    private var firstTimestamp: UInt64 = 0
    private var lastInterceptedTimestamp: UInt64 = 0
    private var firstPressChangeCount = 0
    private var firstPressFocusID: AnyHashable?
    private var firstPressApp: Int32 = 0
    private var firstPressEpoch = 0
    private var firstStepFocusID: AnyHashable?
    private var index = 0                     // history index of what is in the document now
    private var stepsRun = 0
    private var sessionID = 0                 // lets a step that outlives its session know it did
    private var pendingPresses = 0
    private var deciding = false
    private var expiryTimer: Cancellable?

    // Step and clipboard, which can outlive the session
    private var stepInFlight = false
    private var wroteClipboard = false
    private var lastWriteChangeCount = 0
    private var restoreTimer: Cancellable?
    private var restorePending = false        // a restore is owed (timer running or waiting for a step)
    private var restoreDue = false            // restore as soon as the in-flight step finishes

    public init(history: HistoryStore, environment: SessionEnvironment, timings: SessionTimings = .init()) {
        self.history = history
        self.env = environment
        self.timings = timings
    }

    // MARK: - Events from the taps

    /// The listen-only observer saw a qualifying Cmd+V key-down.
    public func observerPress(timestamp: UInt64) {
        switch state {
        case .idle:
            guard !holdConsumed else { return }
            startSession(timestamp: timestamp)
        case .active:
            // The observer is called before the interceptor. If the interceptor
            // has still not reported this press shortly afterwards, it missed
            // it and the press was pasted natively.
            guard timestamp != firstTimestamp else { return }
            env.after(milliseconds: timings.missedPressGrace) { [weak self] in
                guard let self, self.state == .active,
                      self.firstTimestamp < timestamp, self.lastInterceptedTimestamp < timestamp else { return }
                self.giveUp(repost: false)
            }
        case .passive, .frozen:
            break
        }
    }

    /// The interceptor saw a qualifying Cmd+V key-down. Returns true to swallow it.
    public func interceptorPress(timestamp: UInt64) -> Bool {
        if state != .idle && timestamp == firstTimestamp { return false }
        lastInterceptedTimestamp = timestamp
        switch state {
        case .active:
            // Only queue here: this runs inside the tap callback, which must
            // return at once. The decision runs right after, on the session
            // queue, so the taps stay free to report input that arrives while
            // it is being made (D9).
            pendingPresses += 1
            restartExpiry()
            env.after(milliseconds: 0) { [weak self] in self?.pump() }
            return true
        case .frozen:
            return true
        case .idle, .passive:
            // After cycling, the older entry is still on the clipboard until
            // the restore runs; a native paste now would insert it again. So
            // restore first, then paste on the user's behalf.
            guard restorePending else { return false }
            env.after(milliseconds: 0) { [weak self] in self?.restoreThenPaste() }
            return true
        }
    }

    private func restoreThenPaste() {
        guard restorePending, !stepInFlight else { return }   // mid-step: drop the press
        restoreNow()
        if env.commandIsPhysicallyDown && !env.secureInputIsOn { env.postPaste() }
    }

    /// The interceptor saw an auto-repeat of V. Returns true to swallow it.
    public func autoRepeat() -> Bool {
        switch state {
        case .active:
            giveUp(repost: false)
            return state == .frozen
        case .frozen:
            return true
        case .idle, .passive:
            return restorePending
        }
    }

    /// Any other key-down, any other modifier change, or a mouse-down.
    public func otherInput() { endSession() }

    /// The frontmost application changed.
    public func appChanged() { endSession() }

    /// A tap was disabled by the system.
    public func tapDisabled() { endSession() }

    public func commandDown() {
        holdConsumed = false
        if restorePending { restoreNow() }
    }

    public func commandUp() {
        endSession()
        holdConsumed = false
    }

    /// Enabled was switched off or the app is quitting.
    public func shutdown() {
        endSession()
        if restorePending { restoreNow() }
    }

    // MARK: - Session lifecycle

    private func startSession(timestamp: UInt64) {
        state = .active
        sessionID += 1
        holdConsumed = true
        firstTimestamp = timestamp
        lastInterceptedTimestamp = timestamp
        firstPressChangeCount = env.clipboardChangeCount
        firstPressFocusID = env.cachedFocusID
        firstPressApp = env.frontmostAppID
        firstPressEpoch = env.inputEpoch
        firstStepFocusID = nil
        index = 0
        stepsRun = 0
        pendingPresses = 0
        history.trimmingDeferred = true
        env.setInterceptorEnabled(true)
        restartExpiry()
    }

    private func restartExpiry() {
        expiryTimer?.cancel()
        expiryTimer = env.after(milliseconds: timings.expiry) { [weak self] in self?.endSession() }
    }

    private func endSession() {
        guard state != .idle else { return }
        state = .idle
        pendingPresses = 0
        expiryTimer?.cancel()
        expiryTimer = nil
        history.trimmingDeferred = false
        scheduleRestoreOrRelease()
    }

    /// After the session: restore the clipboard if it holds one of our writes,
    /// and keep the interceptor on until that has happened.
    private func scheduleRestoreOrRelease() {
        if wroteClipboard || stepInFlight {
            restorePending = true
            restoreTimer?.cancel()
            restoreTimer = env.after(milliseconds: timings.restoreDelay) { [weak self] in self?.restoreNow() }
        } else {
            env.discardSnapshot()
            env.setInterceptorEnabled(false)
        }
    }

    private func restoreNow() {
        guard restorePending else { return }
        if stepInFlight {
            restoreDue = true
            return
        }
        restoreTimer?.cancel()
        restoreTimer = nil
        restorePending = false
        restoreDue = false
        if wroteClipboard && env.clipboardChangeCount == lastWriteChangeCount {
            env.restoreSnapshot()
        } else {
            env.discardSnapshot()
        }
        wroteClipboard = false
        if state == .idle || state == .passive {
            env.setInterceptorEnabled(false)
        }
    }

    /// Stops replacing for the rest of this hold. Before any step has run the
    /// session goes passive (optionally re-posting the presses it swallowed as
    /// native pastes); after a step it freezes.
    private func giveUp(repost: Bool, pressesToRepost: Int = 0) {
        pendingPresses = 0
        if stepsRun > 0 {
            state = .frozen
            return
        }
        state = .passive
        env.discardSnapshot()
        env.setInterceptorEnabled(false)
        if repost && inputStillBelongsToThisSession {
            for _ in 0..<pressesToRepost { env.postPaste() }
        }
    }

    /// D2 and D9 combined: nothing has happened that would make a synthetic
    /// key land somewhere the user did not intend.
    private var inputStillBelongsToThisSession: Bool {
        env.commandIsPhysicallyDown
            && !env.secureInputIsOn
            && env.frontmostAppID == firstPressApp
            && env.frontmostAppID != env.ownAppID
            && env.inputEpoch == firstPressEpoch
    }

    // MARK: - Deciding and stepping

    private func pump() {
        guard !deciding, !stepInFlight else { return }
        deciding = true
        defer { deciding = false }
        while state == .active, pendingPresses > 0, !stepInFlight {
            pendingPresses -= 1
            decide()
        }
    }

    private func decide() {
        // D2
        guard inputStillBelongsToThisSession else { endSession(); return }

        // D3: the clipboard is ours to cycle.
        let firstStep = stepsRun == 0
        let expectedChangeCount = firstStep ? firstPressChangeCount : lastWriteChangeCount
        if firstStep {
            guard env.clipboardMatchesNewestEntry(), env.clipboardChangeCount == expectedChangeCount else {
                fail(); return
            }
        } else {
            guard env.clipboardChangeCount == expectedChangeCount else { fail(); return }
        }

        // D4: what was just pasted is text (guaranteed by recording; backstop).
        guard index < history.entries.count, !history.entries[index].isBlank else { fail(); return }

        // D5: an older entry exists.
        guard index + 1 < history.entries.count else {
            if firstStep { fail() }
            return                                    // later step: already on the oldest entry
        }
        let older = history.entries[index + 1]

        // D6: focus is in an editable text control.
        guard case .textControl(let focusID) = env.focusedControl() else { fail(); return }

        // D7: focus has not moved.
        if firstStep {
            if let cached = firstPressFocusID, cached != focusID { fail(); return }
        } else if focusID != firstStepFocusID {
            fail(); return
        }

        // D9 (before D8 so a doomed step never forces a snapshot): nothing
        // arrived while the checks above were running.
        guard state == .active, inputStillBelongsToThisSession else { endSession(); return }

        // D8: snapshot the clipboard before touching anything.
        if firstStep {
            guard env.takeSnapshot() else { fail(); return }
            guard state == .active, inputStillBelongsToThisSession else { endSession(); return }
            // The snapshot can take a while; make sure it is still our clipboard.
            guard env.clipboardChangeCount == expectedChangeCount else { fail(); return }
            firstStepFocusID = focusID
        }

        runStep(pasting: older, expectedChangeCount: expectedChangeCount)
    }

    private func fail() {
        let reposts = 1 + pendingPresses
        giveUp(repost: true, pressesToRepost: reposts)
    }

    private func runStep(pasting entry: ClipEntry, expectedChangeCount: Int) {
        stepInFlight = true
        stepsRun += 1
        onEvent?("step \(stepsRun)")
        let session = sessionID
        env.postUndo()
        env.after(milliseconds: timings.undoToWrite) { [self] in
            guard env.clipboardChangeCount == expectedChangeCount else {
                // Someone else owns the clipboard now: do not overwrite it and
                // do not restore over it.
                env.discardSnapshot()
                wroteClipboard = false
                if sessionID == session, state == .active { state = .frozen; pendingPresses = 0 }
                finishStep()
                return
            }
            lastWriteChangeCount = env.write(entry)
            wroteClipboard = true
            if sessionID == session { index += 1 }
            env.after(milliseconds: timings.writeToPaste) { [self] in
                env.postPaste()
                env.after(milliseconds: timings.stepGap) { [self] in finishStep() }
            }
        }
    }

    private func finishStep() {
        stepInFlight = false
        if restoreDue {
            restoreNow()
        } else if state == .idle && !wroteClipboard && restorePending {
            restoreNow()
        }
        pump()
    }
}
