# PasteBack Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A menu-bar macOS app that, while Command is held after a native Cmd+V, replaces the just-pasted text with older clipboard entries on each further V press.

**Architecture:** A Swift package with a pure-logic library (`PasteBackCore`: history store and the paste-session state machine, driven by events and an injected environment) and an AppKit executable (`PasteBack`) that supplies the real environment: event taps, pasteboard, accessibility queries, synthetic keys, menu. All session logic runs on one serial queue; tap callbacks call into it synchronously and get back "swallow or pass".

**Tech Stack:** Swift 6 toolchain (language mode 5), AppKit, CoreGraphics event taps, ApplicationServices accessibility API, ServiceManagement, Swift Testing via `swift test`. No third-party dependencies.

**Spec:** [`docs/design.md`](design.md). Section numbers below (D1–D9, 6.x, R1–R8) refer to it.

## Global Constraints

- macOS 27 or later only.
- Native frameworks only; no third-party runtime dependencies.
- All UI strings, documentation, code comments and commit messages in English.
- Never read document content, text near the caret, caret position or document length.
- History is text-only and memory-only; nothing is written to disk except settings.
- Not sandboxed; built from source; signed with a stable identity, never ad-hoc.
- The first Cmd+V of a hold is never modified, swallowed or delayed (P1).
- Cmd+Z is posted only after D1–D9 pass (P2).
- Bundle identifier `io.github.andyuneducated.PasteBack`. License MIT.

## Review Focus

1. **A stale session after a missed Command-up** (secure input, sleep): a later lone Cmd+V must be native. → Task 3 tests `expiresAfterThreeSeconds`, `stepRequiresCommandPhysicallyDown`.
2. **Keys pressed while a check or step is in flight**: no Cmd+Z after the session ended. → Task 3 test `noUndoWhenSessionEndsBeforePost`.
3. **Clipboard changed by someone else mid-session**: PasteBack must not overwrite or "restore" over it. → Task 3 tests `foreignCopyDuringStepFreezesWithoutRestore`, `restoreSkippedWhenClipboardChanged`.
4. **Whitespace-only, huge, or file-bearing clipboard content**: not recorded, PasteBack stands aside. → Task 2 tests `blankTextNotRecorded`, `oversizeNotRecorded`; Task 5 test `filesNotRecorded`.
5. **Unresolvable V/Z key under an unusual layout**: cycling off rather than a wrong shortcut. → Task 5 test `unresolvedKeyDisablesCycling`.

---

## File Structure

```
Package.swift
Sources/PasteBackCore/
  ClipEntry.swift          entry value type (plain text + optional rich reps)
  HistoryLimits.swift      limits, bounds, menu choices, clamping
  HistoryStore.swift       record, dedupe, trim
  SessionEnvironment.swift protocols the state machine depends on
  PasteSession.swift       state machine of design 6.2–6.7
  TerminalRule.swift       bundle-id list and xterm class check (pure)
Sources/PasteBack/
  main.swift               app entry, wiring
  AppController.swift      owns components, Enabled on/off, lifecycle
  EventTaps.swift          observer + interceptor taps on a dedicated thread
  KeyResolver.swift        layout-aware key codes for V and Z
  KeyPoster.swift          tagged synthetic Cmd+Z / Cmd+V
  SystemClipboard.swift    NSPasteboard polling, filtering, snapshot, restore
  FocusInspector.swift     role query, AX activation, focus-generation observer
  LiveEnvironment.swift    SessionEnvironment backed by the above
  Settings.swift           UserDefaults-backed settings
  MenuBarController.swift  status item and menu
  Permissions.swift        Accessibility and clipboard-access checks, help window
  LoginItem.swift          SMAppService wrapper
Tests/PasteBackCoreTests/
  HistoryStoreTests.swift, HistoryLimitsTests.swift,
  PasteSessionTests.swift, TerminalRuleTests.swift, FakeEnvironment.swift
scripts/build-app.sh       assemble and sign PasteBack.app
scripts/e2e.sh             end-to-end check against TextEdit and Finder
docs/design.md, docs/plan.md, docs/milestone-0.md, docs/manual-checklist.md
README.md, LICENSE, .gitignore, .github/workflows/ci.yml
```

---

### Task 0 (Milestone 0): Verify the untested mechanisms

**Files:** Create `docs/milestone-0.md` (results). Throwaway probe code stays outside the repository.

- [ ] **Step 1:** Two-tap handoff. With a listen-only observer and a disabled interceptor both at session level, send Cmd-down, V, V (60 ms apart), V, Cmd-up to a scratch TextEdit document. Record: did the interceptor receive the first V; did it receive the 2nd and 3rd; did the observer see events the interceptor swallowed; which creation order gives that.
- [ ] **Step 2:** Focus notifications. Register an `AXObserver` for `AXFocusedUIElementChanged` and `AXFocusedWindowChanged` on TextEdit, Chrome and one Electron app; move focus with Tab / by script; record whether notifications arrive.
- [ ] **Step 3:** `AXValue` settable on an editable vs. a read-only field, native and Chrome.
- [ ] **Step 4:** `AXDOMClassList` on the focused element and five ancestors in an Electron editor's integrated terminal; record whether a class starting with `xterm` appears.
- [ ] **Step 5:** Write `docs/milestone-0.md`: one row per question with result, and the decision (two taps or fallback; D7 full or later-steps-only; `AXValue` hardening in or out; xterm rule in or out). Items that could not be run (Teams, Word, fresh user account, input-method composition, Chrome idle) are listed as "not verified".
- [ ] **Step 6:** Commit.

**Done when:** every decision in Step 5 is recorded; later tasks read the decisions from that file.

---

### Task 1 (Milestone 1a): Package skeleton, `ClipEntry`, `HistoryLimits`

**Files:** `Package.swift`, `.gitignore`, `LICENSE`, `Sources/PasteBackCore/ClipEntry.swift`, `Sources/PasteBackCore/HistoryLimits.swift`, `Tests/PasteBackCoreTests/HistoryLimitsTests.swift`, a placeholder `Sources/PasteBack/main.swift`.

**Produces:**

```swift
public struct ClipEntry: Equatable, Sendable {
    public let plainText: String
    public let richReps: [String: Data]   // pasteboard type identifier -> data (RTF, RTFD, HTML, URL)
    public var byteSize: Int { get }      // utf8 count of plainText + sum of richReps sizes
    public init(plainText: String, richReps: [String: Data] = [:])
}

public struct HistoryLimits: Equatable, Sendable {
    public var maxEntries: Int        // default 20, bounds 5...100
    public var maxItemBytes: Int      // default 20 MB, bounds 1 MB...100 MB
    public var maxTotalBytes: Int     // default 200 MB, bounds 50 MB...1 GB
    public static let entryChoices = [5, 10, 20, 50, 100]
    public static let itemChoicesMB = [1, 5, 20, 50, 100]
    public static let totalChoicesMB = [50, 100, 200, 500, 1024]
    public init(maxEntries: Int = 20, maxItemBytes: Int = 20 << 20, maxTotalBytes: Int = 200 << 20)
    public func clamped() -> HistoryLimits   // into bounds; maxItemBytes <= maxTotalBytes
}
```

- [ ] Tests first: `defaultsMatchSpec`, `clampsBelowAndAboveBounds`, `itemLimitLoweredToTotal` (total 50 MB with item 100 MB → item 50 MB). Run, see them fail, implement, see them pass.
- [ ] `swift build` and `swift test` pass. Commit.

### Task 2 (Milestone 1b): `HistoryStore`

**Files:** `Sources/PasteBackCore/HistoryStore.swift`, `Tests/PasteBackCoreTests/HistoryStoreTests.swift`.

**Produces:**

```swift
public final class HistoryStore {
    public private(set) var entries: [ClipEntry]          // newest first
    public var limits: HistoryLimits { get set }           // setting trims unless trimmingDeferred
    public var trimmingDeferred: Bool                      // true during a session; trims when set back to false
    public init(limits: HistoryLimits = .init())
    @discardableResult public func record(_ entry: ClipEntry) -> Bool   // false if rejected
    public func clear()
}
```

Rules: reject blank (empty or whitespace/newline-only) plain text; reject `byteSize > maxItemBytes`; plain text equal to newest → no change (return true); equal to an older entry → move it to front (replacing its reps with the new ones); then trim oldest-first to `maxEntries` and `maxTotalBytes`.

- [ ] Tests: `recordsNewestFirst`, `blankTextNotRecorded`, `oversizeNotRecorded`, `duplicateOfNewestIgnored`, `duplicateOfOlderMovesToFront`, `trimsToEntryCount`, `trimsToTotalBytes`, `loweringLimitTrimsImmediately`, `trimDeferredDuringSession`, `clearEmpties`.
- [ ] Fail, implement, pass. Commit. **Milestone 1 test gate:** `swift test` all green.

---

### Task 3 (Milestone 2): `PasteSession` state machine

**Files:** `Sources/PasteBackCore/SessionEnvironment.swift`, `Sources/PasteBackCore/PasteSession.swift`, `Tests/PasteBackCoreTests/FakeEnvironment.swift`, `Tests/PasteBackCoreTests/PasteSessionTests.swift`.

**Produces:**

```swift
public enum FocusAnswer: Equatable { case textControl(id: AnyHashable), notText }

public protocol SessionEnvironment: AnyObject {
    // system state
    var commandIsPhysicallyDown: Bool { get }
    var secureInputIsOn: Bool { get }
    var frontmostAppID: Int32 { get }
    var ownAppID: Int32 { get }
    var focusGeneration: Int { get }
    func focusedControl() -> FocusAnswer                 // D6, <= 100 ms
    // clipboard
    var clipboardChangeCount: Int { get }
    func syncHistory()                                   // record current clipboard if cyclable
    var clipboardIsNewestEntry: Bool { get }             // non-empty, no files, equals history newest
    func takeSnapshot() -> Bool                          // D8; false if over budget
    func write(_ entry: ClipEntry) -> Int                // returns new change count
    func restoreSnapshot() -> Int?                       // returns new change count; nil if nothing to restore
    func discardSnapshot()
    // output
    func postUndo()
    func postPaste()
    func setInterceptorEnabled(_ on: Bool)
    // time
    func after(milliseconds: Int, _ work: @escaping () -> Void) -> Cancellable
    var nowMilliseconds: Int { get }
}
public protocol Cancellable { func cancel() }

public struct SessionTimings { public var undoToWrite = 60, writeToPaste = 10, stepGap = 40, restoreDelay = 300, expiry = 3000 }

public final class PasteSession {
    public enum State: Equatable { case idle, active, passive, frozen }
    public private(set) var state: State
    public init(history: HistoryStore, environment: SessionEnvironment, timings: SessionTimings = .init())
    // Events. Each returns true if the triggering key event must be swallowed.
    public func firstPress()                       // observer saw the first qualifying Cmd+V
    public func laterPress() -> Bool               // interceptor saw a later qualifying Cmd+V
    public func missedPress()                      // observer saw a qualifying V the interceptor did not
    public func autoRepeat()
    public func otherInput()                       // other key-down, other modifier change, mouse-down
    public func focusOrAppChanged()
    public func commandDown()
    public func commandUp()
    public func tapDisabled()
    public func shutdown()                         // Enabled off or quit: restore now
}
```

All methods are called on one serial queue; `after` callbacks arrive on the same queue. `FakeEnvironment` implements the protocol with a manual clock (`advance(ms:)`), a log of posted keys and writes, and settable answers.

Tests (history C, B, A unless stated; each asserts posted keys, clipboard writes, final state, interceptor state):

- [ ] `firstPressEnablesInterceptorAndPostsNothing`
- [ ] `secondPressUndoesAndPastesB` — order: undo, (60 ms) write B, (10 ms) paste
- [ ] `thirdPressGoesToA`, `fourthPressAtOldestIsDroppedAndStaysActive`
- [ ] `fastPressesQueueAndDoNotOverlap` — three presses at t=0,20,40 → steps strictly sequential
- [ ] `singleEntryGoesPassiveAndRepostsPaste`
- [ ] `clipboardNotNewestEntryGoesPassive` (files / unrecorded / empty)
- [ ] `changeCountMovedSinceFirstPressGoesPassive`
- [ ] `notTextControlGoesPassive`, `focusGenerationChangedGoesPassive`
- [ ] `snapshotOverBudgetGoesPassive`
- [ ] `failureAfterAStepFreezesAndDrops` — later press with `notText` after one step: no repost, state frozen, interceptor still enabled, further presses swallowed
- [ ] `passiveRepostsAllQueuedPresses`
- [ ] `passiveDoesNotRepostWhenCommandUp`
- [ ] `stepRequiresCommandPhysicallyDown`, `secureInputEndsSession`, `frontmostAppChangedEndsSession`, `ownAppFrontmostEndsSession`
- [ ] `noUndoWhenSessionEndsBeforePost` — `otherInput()` arrives while D6 is "in progress" (fake defers the answer) → nothing posted
- [ ] `stepCompletesAfterUndoEvenIfSessionEnds`
- [ ] `queuedPressesDiscardedOnCommandUp`
- [ ] `autoRepeatGoesPassive`, `autoRepeatAfterStepFreezes`
- [ ] `expiresAfterThreeSeconds`
- [ ] `foreignCopyDuringStepFreezesWithoutRestore`
- [ ] `restoreAfter300ms`, `restoreImmediatelyOnCommandDown`, `restoreSkippedWhenClipboardChanged`, `restoreWaitsForInFlightStep`, `shutdownRestoresNow`
- [ ] `historyOrderUnchangedAfterSession`
- [ ] `secondSessionInSameHoldNotStarted` — after a session ended with Command still down, `firstPress()` again does nothing until `commandUp()`
- [ ] `frozenInterceptorDisabledOnCommandUp`
- [ ] `historyTrimDeferredDuringSession`

- [ ] Fail, implement, pass. Commit. **Milestone 2 test gate:** `swift test` all green.

---

### Task 4 (Milestone 3a): `TerminalRule`, `KeyResolver`, `KeyPoster`

**Files:** `Sources/PasteBackCore/TerminalRule.swift`, `Tests/PasteBackCoreTests/TerminalRuleTests.swift`, `Sources/PasteBack/KeyResolver.swift`, `Sources/PasteBack/KeyPoster.swift`.

**Produces:**

```swift
public enum TerminalRule {
    public static let bundleIDs: Set<String>     // the nine identifiers of design 6.5
    public static func isTerminalApp(bundleID: String?) -> Bool
    public static func isEmbeddedTerminal(classLists: [[String]]) -> Bool   // any class with prefix "xterm"
}
final class KeyResolver {            // app target
    private(set) var vKeyCode: CGKeyCode?; private(set) var zKeyCode: CGKeyCode?
    func refresh()                   // UCKeyTranslate with Command modifier over key codes 0...50; called on launch and on input-source change
    static func keyCode(producing character: Character, layoutData: Data, modifiers: UInt32) -> CGKeyCode?
}
final class KeyPoster {
    static let tag: Int64 = 0x5042_4B31
    func postUndo(); func postPaste()     // private-state source, flags = .maskCommand only, key down + up, tagged, posted at .cghidEventTap
}
```

- [ ] Tests: `knownTerminalsMatch`, `otherAppsDoNotMatch`, `xtermClassMatches`, `plainEditorClassesDoNotMatch`.
- [ ] Review Focus 5: `KeyResolver` exposes `var canCycle: Bool` (both codes resolved); covered by an executable self-check `PasteBack --selfcheck keys` that prints the resolved codes and exits non-zero if either is nil (test `unresolvedKeyDisablesCycling` asserts the pure function returns nil for a layout blob with no "v").
- [ ] Commit.

### Task 5 (Milestone 3b): `SystemClipboard`, `EventTaps`, minimal wiring

**Files:** `Sources/PasteBack/SystemClipboard.swift`, `Sources/PasteBack/EventTaps.swift`, `Sources/PasteBack/LiveEnvironment.swift`, `Sources/PasteBack/AppController.swift`, `Sources/PasteBack/main.swift`, `scripts/build-app.sh`, `scripts/e2e.sh`.

**Produces:**

```swift
final class SystemClipboard {
    init(history: HistoryStore)
    static func entry(from item: [String: Data], hasFileURL: Bool, isTransient: Bool) -> ClipEntry?   // pure filter, unit-tested via selfcheck
    func poll()                 // called every 300 ms on the session queue
    // plus the clipboard members of SessionEnvironment
}
final class EventTaps {
    init(queue: DispatchQueue, resolver: KeyResolver, session: PasteSession)
    func start() -> Bool; func stop()
    func setInterceptorEnabled(_ on: Bool)
}
```

- Tap arrangement and whether the fallback is used come from `docs/milestone-0.md`.
- Snapshot budget: 50 ms and `maxTotalBytes`.
- `scripts/build-app.sh`: `swift build -c release`, assemble `build/PasteBack.app` (Info.plist with `LSUIElement`, bundle id, version), sign with the identity in `$PASTEBACK_SIGN_IDENTITY` or the first "Apple Development" identity found; fail if none.
- `scripts/e2e.sh`: starts the built app, puts three known strings on the clipboard in order, opens a new TextEdit document, sends Cmd-down V V V Cmd-up through System Events, asserts the document text equals the oldest string, asserts the clipboard equals the newest string 600 ms later, then a single Cmd+V appends the newest. Second case: focus Finder's file list, send V V, assert no step ran (via the app's debug log). Closes only the document it created. Restores the clipboard it found (text only).
- [ ] `PasteBack --selfcheck clipboard` covers `filesNotRecorded`, transient skipped, text-only recorded.
- [ ] **Milestone 3 test gate:** `swift test` green; `scripts/e2e.sh` TextEdit case passes with D6/D7 stubbed to "text control". Commit.

---

### Task 6 (Milestone 4): `FocusInspector`

**Files:** `Sources/PasteBack/FocusInspector.swift`; modify `LiveEnvironment.swift`, `AppController.swift`, `scripts/e2e.sh`.

**Produces:**

```swift
final class FocusInspector {
    init(queue: DispatchQueue, onFocusChange: @escaping () -> Void)
    private(set) var focusGeneration: Int
    func appActivated(_ app: NSRunningApplication)     // AX activation, observer registration, generation += 1
    func focusedControl(in pid: pid_t, bundleID: String?) -> FocusAnswer   // roles, secure subrole, terminal rule, 100 ms timeout
}
```

- Whitelist: `AXTextArea`, `AXTextField`; reject subrole `AXSecureTextField`; apply `TerminalRule`. Hardenings per `docs/milestone-0.md`.
- After a `notText` answer in an app, re-run activation for that app.
- [ ] **Milestone 4 test gate:** `swift test` green; `scripts/e2e.sh` with the real inspector: TextEdit cycles, Finder does not, Terminal does not; Chrome textarea cycles (a local HTML file, opened and closed by the script). Commit.

### Task 7 (Milestone 5): Settings, menu, permissions, login item

**Files:** `Sources/PasteBack/Settings.swift`, `MenuBarController.swift`, `Permissions.swift`, `LoginItem.swift`; modify `AppController.swift`.

- Menu exactly as design 6.9: `Enabled`, `History Size ▸`, `Max Item Size ▸`, `Max Total Size ▸`, `Clear History`, `Launch at Login`, `Quit PasteBack`. Submenu items show the choices from `HistoryLimits` with a checkmark on the current one.
- `Settings` keys: `enabled` (default true), `maxEntries`, `maxItemMB`, `maxTotalMB`, all clamped on load.
- Enabled off → `session.shutdown()`, taps stopped, polling stopped. On → seed the current clipboard, start.
- Permissions: no Accessibility → warning icon, help window ("PasteBack needs Accessibility access to see Cmd+V and to send undo and paste…", button "Open System Settings"), poll `AXIsProcessTrusted()` every 2 s, start when granted. Clipboard access per design 6.9.
- [ ] **Milestone 5 test gate:** `swift test` green; e2e passes; `PasteBack --selfcheck settings` round-trips and clamps; toggling Enabled off makes the e2e TextEdit case paste natively three times (asserted by the script). Commit.

### Task 8 (Milestone 6): README, checklist, CI, publish

**Files:** `README.md`, `docs/manual-checklist.md`, `.github/workflows/ci.yml`.

- README: badges (Swift, macOS 27+, MIT, CI) at the top; what it does; a Mermaid decision flow (design 6.4) and a Mermaid sequence diagram of one step; build and install; granting Accessibility; compatibility table (only what was actually verified, marked as such); known limitations (design section 8 in plain words); privacy statement.
- CI: `swift build` and `swift test` on a macOS runner.
- [ ] **Milestone 6 test gate:** full `swift test`, full `scripts/e2e.sh`, `scripts/build-app.sh` from a clean clone in a temp directory.
- [ ] Create the public GitHub repository under the owner's account and push.
