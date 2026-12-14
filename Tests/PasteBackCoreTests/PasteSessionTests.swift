import Foundation
import Testing
@testable import PasteBackCore

@Suite struct PasteSessionTests {
    let env = FakeEnvironment()
    let history = HistoryStore()
    let session: PasteSession

    init() {
        for t in ["A", "B", "C"] { history.record(ClipEntry(plainText: t)) }   // newest first: C, B, A
        session = PasteSession(history: history, environment: env)
    }

    /// First press at timestamp 1; later presses use increasing timestamps.
    func first() { session.observerPress(timestamp: 1) }
    @discardableResult func press(_ ts: UInt64) -> Bool {
        // Real order (milestone 0, confirmed end to end): the observer, created
        // last, is called first; the interceptor right after it.
        session.observerPress(timestamp: ts)
        let swallowed = session.interceptorPress(timestamp: ts)
        env.advance(0)   // the decision runs after the tap callback has returned
        return swallowed
    }

    @Test func firstPressEnablesInterceptorAndPostsNothing() {
        first()
        #expect(session.state == .active)
        #expect(env.interceptorEnabled)
        #expect(env.log.isEmpty)
        #expect(!session.interceptorPress(timestamp: 1))   // the first press itself is never swallowed
    }

    @Test func secondPressUndoesAndPastesB() {
        first()
        #expect(press(2))
        env.advance(200)
        #expect(env.log == ["snapshot", "undo@0", "write:B", "paste@70"])
        #expect(session.state == .active)
    }

    @Test func thirdPressGoesToA() {
        first(); press(2); env.advance(200); press(3); env.advance(200)
        #expect(env.actions == ["snapshot", "undo", "write:B", "paste", "undo", "write:A", "paste"])
    }

    @Test func fourthPressAtOldestIsDroppedAndStaysActive() {
        first(); press(2); env.advance(200); press(3); env.advance(200)
        let before = env.log
        #expect(press(4))
        env.advance(200)
        #expect(env.log == before)
        #expect(session.state == .active)
    }

    @Test func fastPressesQueueAndDoNotOverlap() {
        first()
        press(2); env.advance(20); press(3); env.advance(20); press(4)
        env.advance(500)
        #expect(env.log == ["snapshot", "undo@0", "write:B", "paste@70", "undo@110", "write:A", "paste@180"])
    }

    @Test func singleEntryGoesPassiveAndRepostsPaste() {
        history.clear(); history.record(ClipEntry(plainText: "only"))
        first()
        #expect(press(2))
        #expect(env.actions == ["paste"])
        #expect(session.state == .passive)
        #expect(!env.interceptorEnabled)
        #expect(!press(3))
    }

    @Test func clipboardNotNewestEntryGoesPassive() {
        env.matchesNewest = false
        first(); press(2)
        #expect(env.actions == ["paste"])
        #expect(session.state == .passive)
    }

    @Test func changeCountMovedSinceFirstPressGoesPassive() {
        first()
        env.clipboardChangeCount += 1
        press(2)
        #expect(env.actions == ["paste"])
        #expect(session.state == .passive)
    }

    @Test func notTextControlGoesPassive() {
        env.focusAnswer = .notText
        first(); press(2)
        #expect(env.actions == ["paste"])
        #expect(session.state == .passive)
    }

    @Test func focusMovedSinceFirstPressGoesPassive() {
        first()
        env.focusAnswer = .textControl(id: AnyHashable("other field"))
        press(2)
        #expect(env.actions == ["paste"])
        #expect(session.state == .passive)
    }

    @Test func unknownCachedFocusStillAllowsFirstStep() {
        env.cachedFocusID = nil
        first(); press(2); env.advance(200)
        #expect(env.actions == ["snapshot", "undo", "write:B", "paste"])
    }

    @Test func snapshotOverBudgetGoesPassive() {
        env.snapshotOK = false
        first(); press(2)
        #expect(env.actions == ["paste"])
        #expect(session.state == .passive)
    }

    @Test func failureAfterAStepFreezesAndDrops() {
        first(); press(2); env.advance(200)
        env.focusAnswer = .notText
        let before = env.log
        #expect(press(3))
        env.advance(200)
        #expect(env.log == before)
        #expect(session.state == .frozen)
        #expect(env.interceptorEnabled)
        #expect(press(4))
        #expect(env.log == before)
    }

    @Test func focusMovedBetweenStepsFreezes() {
        first(); press(2); env.advance(200)
        env.focusAnswer = .textControl(id: AnyHashable("other field"))
        press(3)
        #expect(session.state == .frozen)
    }

    @Test func passiveRepostsAllQueuedPresses() {
        // Make the first decision fail only after two more presses are queued:
        // the focus query is the point where they arrive.
        env.focusAnswer = .notText
        first()
        env.onFocusQuery = { [session, env] in
            env.onFocusQuery = nil
            _ = session.interceptorPress(timestamp: 3)
            _ = session.interceptorPress(timestamp: 4)
        }
        press(2)
        #expect(env.actions == ["paste", "paste", "paste"])
    }

    @Test func passiveDoesNotRepostWhenCommandUp() {
        env.focusAnswer = .notText
        first()
        env.onFocusQuery = { [env] in env.commandIsPhysicallyDown = false }
        press(2)
        #expect(env.log.isEmpty)
    }

    @Test func stepRequiresCommandPhysicallyDown() {
        first()
        env.commandIsPhysicallyDown = false
        #expect(press(2))
        env.advance(200)
        #expect(env.log.isEmpty)
        #expect(session.state == .idle)
    }

    @Test func secureInputEndsSession() {
        first()
        env.secureInputIsOn = true
        press(2); env.advance(200)
        #expect(env.log.isEmpty)
        #expect(session.state == .idle)
    }

    @Test func frontmostAppChangedEndsSession() {
        first()
        env.frontmostAppID = 200
        press(2); env.advance(200)
        #expect(env.log.isEmpty)
        #expect(session.state == .idle)
    }

    @Test func ownAppFrontmostEndsSession() {
        env.frontmostAppID = env.ownAppID
        first(); press(2); env.advance(200)
        #expect(env.log.isEmpty)
        #expect(session.state == .idle)
    }

    @Test func noUndoWhenSessionEndsBeforePost() {
        first()
        env.onFocusQuery = { [env] in env.inputEpoch += 1 }   // a key arrived during the focus query
        press(2); env.advance(200)
        #expect(env.log.isEmpty)
        #expect(session.state == .idle)
    }

    @Test func stepCompletesAfterUndoEvenIfSessionEnds() {
        first(); press(2)
        env.advance(30)
        session.otherInput()
        env.advance(200)
        #expect(env.actions.prefix(4) == ["snapshot", "undo", "write:B", "paste"])
    }

    @Test func queuedPressesDiscardedOnCommandUp() {
        first(); press(2); press(3)
        session.commandUp()
        env.advance(1000)
        #expect(env.actions == ["snapshot", "undo", "write:B", "paste", "restore"])
    }

    @Test func autoRepeatGoesPassive() {
        first()
        #expect(!session.autoRepeat())
        #expect(session.state == .passive)
        #expect(!env.interceptorEnabled)
    }

    @Test func autoRepeatAfterStepFreezes() {
        first(); press(2); env.advance(200)
        #expect(session.autoRepeat())
        #expect(session.state == .frozen)
    }

    @Test func missedPressGoesPassiveWithoutRepost() {
        first()
        session.observerPress(timestamp: 2)   // the interceptor never gets timestamp 2
        #expect(session.state == .active)     // it may still arrive: the observer is called first
        env.advance(50)
        #expect(session.state == .passive)
        #expect(env.log.isEmpty)
    }

    @Test func expiresAfterThreeSeconds() {
        first()
        env.advance(3001)
        #expect(session.state == .idle)
        #expect(!env.interceptorEnabled)
        #expect(!press(2))
        #expect(env.log.isEmpty)
    }

    @Test func foreignCopyDuringStepFreezesWithoutRestore() {
        first(); press(2)
        env.advance(30)
        env.clipboardChangeCount += 1          // someone else copied during the wait
        env.advance(200)
        #expect(env.actions == ["snapshot", "undo"])
        #expect(session.state == .frozen)
        session.commandUp()
        env.advance(1000)
        #expect(!env.actions.contains("restore"))
        #expect(!env.hasSnapshot)
    }

    @Test func restoreAfter300ms() {
        first(); press(2); env.advance(200)
        session.commandUp()
        env.advance(299)
        #expect(!env.actions.contains("restore"))
        env.advance(2)
        #expect(env.actions.last == "restore")
        #expect(!env.interceptorEnabled)
    }

    @Test func restoreImmediatelyOnCommandDown() {
        first(); press(2); env.advance(200)
        session.commandUp()
        env.advance(50)
        session.commandDown()
        #expect(env.actions.last == "restore")
    }

    @Test func restoreSkippedWhenClipboardChanged() {
        first(); press(2); env.advance(200)
        env.clipboardChangeCount += 1          // the user copied something new
        session.commandUp()
        env.advance(1000)
        #expect(!env.actions.contains("restore"))
        #expect(!env.hasSnapshot)
    }

    @Test func restoreWaitsForInFlightStep() {
        first(); press(2)
        env.advance(30)
        session.commandUp()
        session.commandDown()                  // asks for an immediate restore mid-step
        #expect(!env.actions.contains("restore"))
        env.advance(200)
        #expect(env.actions == ["snapshot", "undo", "write:B", "paste", "restore"])
    }

    @Test func shutdownRestoresNow() {
        first(); press(2); env.advance(200)
        session.shutdown()
        #expect(env.actions.last == "restore")
        #expect(session.state == .idle)
    }

    @Test func noRestoreWhenNothingWasWritten() {
        first()
        session.commandUp()
        env.advance(1000)
        #expect(env.log.isEmpty)
    }

    @Test func historyOrderUnchangedAfterSession() {
        first(); press(2); env.advance(200); session.commandUp(); env.advance(1000)
        #expect(history.entries.map(\.plainText) == ["C", "B", "A"])
        // And the next hold starts from the newest entry again, not from where the last one stopped.
        session.commandDown(); session.observerPress(timestamp: 20); press(21); env.advance(200)
        #expect(env.actions.suffix(3) == ["undo", "write:B", "paste"])
    }

    @Test func secondSessionInSameHoldNotStarted() {
        first()
        session.otherInput()
        #expect(session.state == .idle)
        session.observerPress(timestamp: 5)
        #expect(session.state == .idle)
        session.commandUp(); session.commandDown()
        session.observerPress(timestamp: 6)
        #expect(session.state == .active)
    }

    @Test func pressAfterCyclingRestoresThenPastes() {
        first(); press(2); env.advance(200)
        session.otherInput()                   // session over, Command still held, B on the clipboard
        #expect(press(3))                      // a native paste now would insert B again
        #expect(env.actions.suffix(2) == ["restore", "paste"])   // so: restore first, then paste
        #expect(!press(4))
    }

    @Test func interceptorCallbackNeverDecidesInline() {
        first()
        session.observerPress(timestamp: 2)
        #expect(session.interceptorPress(timestamp: 2))
        #expect(env.log.isEmpty)               // nothing happens inside the tap callback
        env.advance(0)
        #expect(env.actions == ["snapshot", "undo"])
    }

    @Test func clipboardChangedDuringChecksSendsNoUndo() {
        first()
        env.onSnapshot = { [env] in env.clipboardChangeCount += 1 }
        press(2); env.advance(200)
        #expect(!env.actions.contains("undo"))
        #expect(session.state == .passive)
    }

    @Test func oldStepDoesNotTouchANewSession() {
        first(); press(2)
        env.advance(30)
        env.clipboardChangeCount += 1          // a foreign copy: the old step will abort
        session.commandUp(); session.commandDown()
        session.observerPress(timestamp: 9)    // new hold, new session
        env.advance(200)
        #expect(session.state == .active)
    }

    @Test func frozenInterceptorDisabledAfterCommandUp() {
        first(); press(2); env.advance(200)
        env.focusAnswer = .notText
        press(3)
        session.commandUp()
        env.advance(1000)
        #expect(session.state == .idle)
        #expect(!env.interceptorEnabled)
    }

    @Test func historyTrimDeferredDuringSession() {
        first()
        history.limits = HistoryLimits(maxEntries: 5)
        for i in 1...6 { history.record(ClipEntry(plainText: "n\(i)")) }
        #expect(history.entries.count == 9)
        session.commandUp()
        #expect(history.entries.count == 5)
    }
}
