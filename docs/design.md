# PasteBack — Design and Implementation Outline

Date: 2026-12-13 (replaces the 2026-12-12 draft)
Status: approved by the owner on 2026-12-13, including both open questions of section 7

"PasteBack" is a working name.

## 1. Intent

Existing macOS clipboard managers (Maccy, Raycast, Paste, Alfred) open a window,
you find the entry, select it, confirm. Jumpcut and Flycut show an overlay while
a hotkey is held. All of them paste exactly once and need a separate hotkey.

PasteBack has no window and no new hotkey. You paste with Cmd+V as always. If
what appeared is not what you wanted, keep Cmd held and press V again: the text
you just pasted is replaced, in place, by the previous clipboard entry. Each
further press goes one entry further back.

The owner wants the simplest possible tool: one interaction, no picker UI.

## 2. The two principles

The owner stated two principles. Every rule below is judged against them.

**P1 — The first paste is the system's, not ours.** The first Cmd+V of a Cmd
hold travels the native path. PasteBack does not modify it, delay it, or do any
work in response to it. PasteBack becomes active only on the second V.

**P2 — Undo must not undo anything else.** PasteBack sends Cmd+Z only to remove
a paste that PasteBack has reason to believe just happened. When in doubt it
does nothing and the key press behaves natively.

Section 7 states exactly how far each principle is met and what is left over.

## 3. Goals, non-goals, anti-goals

**Goals**

- A single Cmd+V is native in every respect.
- While Cmd stays held, each additional V replaces what was just pasted with the
  next older history entry, when it is safe to do so.
- History covers text, plain and rich. (Images were dropped on 2026-12-13, see
  section 7.)
- Open source, usable by strangers: English everywhere, a README they can follow.

**Non-goals**

- iOS.
- A history window, overlay, search, pinning, sync.
- Persisting history across quits or restarts.
- Files or images in history. Copying one makes PasteBack stand aside: Cmd+V is
  native until text is copied again.
- Reading document content. PasteBack never reads the text of the document, the
  text around the caret, the caret position, or the document length. (Owner's
  decision; it rules out "verify the paste, then replace".)
- User-editable per-app lists. (There is one built-in, non-editable terminal
  rule, 6.5.)
- Special handling of passwords (owner's decision: they stay in history).
- Mac App Store distribution.

**Anti-goals**

- A single Cmd+V that is slower than, or different from, native paste.
- Laggy typing system-wide.
- An undo that removes the user's own work.
- The system clipboard still holding an old entry when the user next pastes.
- Clipboard contents written to disk or sent anywhere.

## 4. Constraints

- macOS 27 or later only.
- Swift, native frameworks only, no third-party runtime dependencies.
- Requires the Accessibility permission.
- All UI strings, documentation, code comments and commit messages in English.
- Not sandboxed. Distributed as source that people build themselves.

## 5. Approaches

| | A. Paste on release | B. Undo, then paste (chosen) | C. Verify, select, overwrite |
|---|---|---|---|
| How | Swallow Cmd+V, show an overlay while cycling, paste once on Cmd release | First V is native; each later V sends Cmd+Z, puts the older entry on the clipboard, sends Cmd+V | Read the text before the caret to confirm the paste, select it through the Accessibility API, paste over it |
| First paste | Delayed until release (breaks P1) | Native | Native |
| Reads the document | No | No | Yes (rejected by the owner) |
| User's later Cmd+Z | One step | One step | One step per cycled entry (owner disliked this) |
| Can touch unrelated content | No | Only if a guard is fooled (section 7) | No |
| Works in | Every app | Whitelisted text controls | Apps that expose text ranges |

The owner chose **B with guards that never read content**: a clipboard check, a
focused-control-type whitelist, and a "what we just pasted is text" whitelist.
A hybrid of B and C was rejected as too complex. A remains the fallback design
if B's residual risk turns out to be unacceptable in practice.

Prior art: Paste Switch (closed source) does B with a "previous text is still
directly before the cursor" check, i.e. it reads the document. No tool was found
that does B without reading.

### What the throwaway spikes established (macOS 27.2.1)

| Question | Result |
|---|---|
| Undo-then-paste, manual test by the owner | Correct in Claude desktop, Chrome, Notes, Teams; 72–83 ms per step. Terminal: undo has no effect, entries concatenate |
| Clipboard restored after the session | Yes, about 300 ms after release |
| Background clipboard reads | Not blocked (`NSPasteboard.accessBehavior` = always allow on this Mac) |
| Focused control's role, native apps | TextEdit and Notes report `AXTextArea`; Finder's file list reports `AXOutline` |
| Focused control's role, Chromium/Electron | Nothing by default. After enabling accessibility (section 6.5) Chrome textarea and contenteditable, Cursor's editor and Claude's input all report `AXTextArea`; 1–3 s warm-up |
| Terminal's role | `AXTextArea` (so the role whitelist alone does not exclude it) |
| Listen-only event tap | Can be created with only the Accessibility permission and receives key events |

Not tested: Teams and Word role reporting, enabling the
intercepting tap on demand (section 6.2), the cost of enabled accessibility in
Chromium apps.

## 6. Behaviour and decision logic

### 6.1 Vocabulary

- **Hold**: from the Command flag becoming set to it becoming clear (either
  Command key; Caps Lock and Fn are ignored everywhere).
- **Qualifying Cmd+V**: key-down of the key that produces "v" in the current
  layout with Command held, Command the only modifier, not an auto-repeat.
- **First press**: the first qualifying Cmd+V in a hold.
- **Session**: starts at the first press, ends per 6.6. At most one per hold.
- **Step**: one replacement (Cmd+Z, clipboard write, Cmd+V).
- **Passive**: end state of a session in which no step ran. PasteBack does
  nothing more in this hold; the interceptor is disabled; keys are native.
- **Frozen**: end state of a session in which at least one step ran. Further
  qualifying Cmd+V presses in this hold are swallowed and dropped (a native
  paste here would insert the older entry a second time).
- **Tagged event**: a key event PasteBack posted itself. Both taps ignore tagged
  events before applying any rule in this document.

### 6.2 Two event taps (how P1 is met)

- **Observer tap** — listen-only: key-down, modifier changes, mouse-down (all
  buttons). A listen-only tap cannot alter or hold back events. It is the only
  tap that handles the first press.
- **Interceptor tap** — can swallow events, key-down only. Disabled except
  between a first press and the end of that session.

On a first press the observer does three things and nothing else: starts the
session, records two things it already has or can read in one call (the cached focused
element reference of 6.5 and the pasteboard change count), and enables the interceptor.
No clipboard content is read, no accessibility query is made, nothing is posted.

- If the interceptor also receives the first-press event (same timestamp) it
  passes it through.
- The observer is called before the interceptor. A later qualifying Cmd+V that
  the interceptor has not reported 30 ms after the observer saw it was pasted
  natively: the session goes passive, or frozen if a step has run.
- Callbacks run on one dedicated thread, never the main thread, and only inspect
  the event and update small state. A swallowed press is only queued inside the
  callback; its decision (6.4) and step run afterwards on the session queue, so
  the taps stay free to report input that arrives meanwhile.
- If the system disables a tap: re-enable it and end the session.

Milestone 0 confirmed this arrangement (`docs/milestone-0.md`); the fallback
below was not needed.

**Fallback** (not used): one always-enabled intercepting tap that returns
the first press untouched (what the spike used; it worked). Costs of the
fallback: every key-down on the system passes through PasteBack's callback, so a
stall in it stalls typing until the system disables the tap; and the tap must be
removed as soon as the Accessibility permission is revoked.

### 6.3 What happens on each event during a hold

| Event | Action |
|---|---|
| First press | Native. Observer starts the session (6.2). |
| Later qualifying Cmd+V, session active | Swallowed, queued for the worker (6.4). |
| Later qualifying Cmd+V, session frozen | Swallowed, dropped. |
| Later qualifying Cmd+V, session passive or ended | Native. Exception: if a session of this hold wrote the clipboard and the restore has not run yet, PasteBack restores first and then posts the paste itself, so the older entry is not inserted again. |
| Auto-repeat of V | Native. Session goes passive (frozen if a step ran). |
| Any other key-down, any other modifier change | Native. Session ends. |
| Mouse-down, frontmost app change | Session ends. |
| 3 s since the last qualifying press | Session ends. |
| Command flag clears | Session ends; hold ends. |

### 6.4 The decision for one swallowed press

The worker evaluates these in order; the first failing check decides.

| # | Check | Uses | 
|---|---|---|
| D1 | Session still active (same session generation as when the press was queued) | internal state |
| D2 | Command is physically down (`CGEventSource.flagsState`); secure input is off; frontmost app is unchanged since the first press and is not PasteBack | system state |
| D3 | **Clipboard is ours to cycle.** First step: change count equals the one recorded at the first press; clipboard is non-empty, has no files, and is the newest history entry (sync now if the poll has not seen it). Later steps: change count is still the one from PasteBack's last write | clipboard types, change count |
| D4 | **What was just pasted is text**: guaranteed by the recording rule (6.8), re-asserted here as a backstop | history metadata |
| D5 | **An older entry exists** | history |
| D6 | **Focus is in a text input**: the frontmost app's focused element has a whitelisted role (6.5), answered within 100 ms | control role, subrole |
| D7 | **Focus has not moved since the first press**: the focused element is the element cached before the first press (6.5), and on later steps the first step's element | element identity |
| D8 | First step only: the clipboard snapshot (6.7) completes within its budget | clipboard |
| D9 | Immediately before posting: D1 again | internal state |

Outcome of a failed check:

| Failed | No step has run yet | A step has run |
|---|---|---|
| D1, D9 | Drop the press | Drop the press |
| D2 | Session ends, drop | Session ends, drop |
| D5 | Passive | Stay active, drop (already on the oldest entry) |
| D3, D4, D6, D7, D8 | Passive | Frozen |

**Going passive** re-posts, as tagged Cmd+V events, the press being decided and
every press still queued, so the user gets the native repeated paste they would
have had without PasteBack — but only if D1 and D2 still hold at that moment;
otherwise they are dropped.

**The step** (all posts from a private event source with explicit Command flag,
so the user's physical modifiers cannot leak in):

1. Post Cmd+Z.
2. Wait 60 ms.
3. If the clipboard change count is no longer what D3 saw: stop, go frozen, do
   not restore (someone else owns the clipboard now).
4. Write the older entry, marked transient. Wait 10 ms. Post Cmd+V.
5. Wait 40 ms before the next queued press is decided.

Once Cmd+Z has been posted, steps 2–4 complete even if the session ends.
One step costs about 70 ms plus the checks; presses faster than about 110 ms
apart queue up. Constants are internal and tunable.

```mermaid
flowchart TD
    A[Qualifying Cmd+V] --> B{First in this hold?}
    B -- yes --> N[Native paste. Start session, enable interceptor]
    B -- no --> C{Session state}
    C -- passive or ended --> N2[Native]
    C -- frozen --> X[Swallow, drop]
    C -- active --> S[Swallow, queue]
    S --> D{D1-D2: session, Cmd down, same app}
    D -- no --> X
    D -- yes --> E{D3-D4: clipboard ours, last paste was text}
    E -- no --> P[Passive if no step ran, else frozen]
    E -- yes --> F{D5: older entry?}
    F -- no --> P2[Passive if no step ran, else drop]
    F -- yes --> G{D6-D8: text control, focus unmoved, snapshot ok}
    G -- no --> P
    G -- yes --> R[Cmd+Z, write older entry, Cmd+V]
```

### 6.5 Focus: whitelist, activation, focus generation

**Whitelisted roles** (my call): `AXTextArea`, `AXTextField` (which includes
search fields). Rejected: subrole `AXSecureTextField`; `AXComboBox` (a
select-only combo box accepts no paste); no answer, error, timeout, any other
role. The query goes to the frontmost app's accessibility element, not the
system-wide element.

**Terminal rule** (built in, not editable; approved by the owner). D6 fails when
either holds:

- the frontmost app's bundle identifier is a known terminal emulator:
  `com.apple.Terminal`, `com.googlecode.iterm2`, `dev.warp.Warp-Stable`,
  `net.kovidgoyal.kitty`, `org.alacritty`, `com.github.wez.wezterm`,
  `com.mitchellh.ghostty`, `co.zeit.hyper`, `org.tabby`;
- the focused element, or one of its first five ancestors, has an
  `AXDOMClassList` containing a class that starts with `xterm` (terminals
  embedded in Cursor, VS Code and other Electron apps). This reads control
  metadata, not content. To be confirmed in milestone 0.

**Activation.** Chromium and Electron apps answer accessibility queries only
when they believe an assistive tool is present. Whenever an app becomes
frontmost, and again after any D6 failure in such an app, PasteBack sets
`AXManualAccessibility` on the app element (errors ignored) and issues one
focused-element query. If the app rejected that switch and still reports no
focused element at all, PasteBack sets `AXEnhancedUserInterface` as a fallback:
Chromium apps that are not Electron (Microsoft Teams) react only to it. It can
disturb window managers and animations, hence fallback only. Chromium may switch accessibility off again
after a period without queries; re-activation on app activation covers that, and
a failed D6 is always safe.

Cost, for the README: these apps maintain an accessibility tree while enabled,
as with a screen reader or text expander; cycling is unavailable for 1–3 s after
first activation. The overhead has not been measured.

**Focus identity** (revised after milestone 0, see `docs/milestone-0.md`). On app
activation PasteBack registers an accessibility observer on that app for
"focused element changed" and "focused window changed". On each notification it
re-reads which element is focused and caches the reference (not its content).
The first press copies the cached reference; D7 requires the element queried at
D6 to be that same element, and later steps to be on the first step's element.
Notifications themselves do not end a session: native text views post them on
every paste. If nothing was cached, D7 applies to later steps only.

**Key resolution.** The key codes for "v" and "z" are resolved from the current
keyboard layout with the Command modifier applied (layouts such as
"Dvorak – QWERTY ⌘" differ under Command), and re-resolved when the input source
changes. If either cannot be resolved, cycling is off. Posting the wrong key
would be an arbitrary Cmd shortcut, so this is covered by tests.

**Read-only fields** (adopted after milestone 0): D6 also requires the focused
element's `AXValue` attribute to be reported settable. This reads no content.

**Candidate hardening, not yet verified:**

- Input-method composition: if an input method is active and the last key-down
  before the first press was a composing key with no commit key after it, do not
  start a session. First test what Notes and Chrome actually do with Cmd+V and
  Cmd+Z during composition.

### 6.6 Session end

The session ends on the events in 6.3. On every kind of end:

- Presses still queued are discarded (running them after the user has moved on
  could undo something else).
- A step whose Cmd+Z is already posted completes.
- The interceptor is disabled, unless the session is frozen and Command is still
  down, in which case it stays enabled until the hold ends.
- If the session wrote to the clipboard, the restore (6.7) is scheduled.

History order never changes because of a session. After pasting B, the next
single Cmd+V pastes C.

### 6.7 Clipboard snapshot and restore

A step puts an older entry on the system clipboard; the original must be back
before the user's next paste.

- **Snapshot** (D8): before the first Cmd+Z of a session, copy every item and
  type on the clipboard, including app-private types, so the restore loses
  nothing. Budget: 50 ms and the total history size limit. Reading every type
  makes the source app render data it only promised, which can be slow; if the
  budget is exceeded the session goes passive and nothing has been touched.
- **Restore** runs on the worker, after any in-flight step, at the earliest of:
  300 ms after the session ends; the Command flag becoming set again; Enabled
  being switched off; the app quitting. The 300 ms exists because the target app
  reads the clipboard asynchronously.
- **Skip** the restore if the change count is no longer the one from PasteBack's
  last write. After a restore, the new change count is bound to the newest
  history entry so D3 recognises it.
- PasteBack's own writes are never recorded in history.

A restored clipboard has PasteBack as its owner; a source app's "live" copy
state (Excel's marching ants) is gone. Only sessions that ran a step are
affected.

### 6.8 History

The change count is polled about every 300 ms. The current clipboard content is
seeded as the first entry on launch, on Enabled, and after Clear History.

**Recorded** when the clipboard has a plain-text representation that is not
empty or whitespace-only. Stored with it, when present: RTF, RTFD, HTML, URL.
Nothing else is stored. For multi-item clipboards the first item is used.

**Not recorded** when it contains files (any file-URL type), has no plain text
(images, PDF fragments, app-private data), or exceeds the per-item limit (sum of
stored representations).
When the current clipboard content is not recorded, D3 fails and PasteBack stays
out of the way.

Consequence the owner accepted: content with both a private format and text
(Excel cells) pastes perfectly as the latest copy; reached by cycling, only the
standard types are pasted.

- Memory only; gone when the app quits.
- User-adjustable limits with fixed bounds (the bounds are my call):

  | Limit | Default | Minimum | Maximum | Menu choices |
  |---|---|---|---|---|
  | History size (entries) | 20 | 5 | 100 | 5 / 10 / 20 / 50 / 100 |
  | Per-item size | 20 MB | 1 MB | 100 MB | 1 / 5 / 20 / 50 / 100 MB |
  | Total history size | 200 MB | 50 MB | 1 GB | 50 / 100 / 200 / 500 MB / 1 GB |

- Oldest entries are dropped first. Lowering a limit trims at once, but never
  during a session (deferred to its end). Choosing a total below the per-item
  limit lowers the per-item limit to match.
- Password-manager content (`org.nspasteboard.ConcealedType`) is recorded.
- *My calls:* a copy byte-identical in its plain text to the newest entry adds nothing; identical to an
  older entry moves that entry to the front. Copies marked
  `org.nspasteboard.TransientType` or `AutoGeneratedType` are skipped, also when
  they are marked concealed as well (the source has said the content is about to
  be removed).

### 6.9 User interface

Menu bar icon only; no Dock icon; no windows except permission help.

```
 [icon]
 ┌─────────────────────────────┐
 │ ✓ Enabled                   │
 │   History Size           ▸  │
 │   Max Item Size          ▸  │
 │   Max Total Size         ▸  │
 │   Clear History             │
 │ ─────────────────────────── │
 │   Launch at Login           │
 │ ─────────────────────────── │
 │   Quit PasteBack            │
 └─────────────────────────────┘
```

- **Enabled** off: pending restore runs, both taps are removed, polling stops,
  history is kept in memory.
- **Launch at Login**: off by default.
- Settings persist; history does not.
- **Permission onboarding:** without Accessibility the icon shows a warning
  state, no taps are installed, and a small window explains why, with a button
  to the right pane of System Settings. The app polls the permission and
  activates by itself once it is granted.
- **Clipboard access** (*my call*): if `NSPasteboard.accessBehavior` is "deny",
  show the warning state and explain how to allow it. If it is "ask" or the
  default, do one deliberate read at launch so the system prompt appears then
  rather than at a later background poll (implemented; not yet observed on a
  Mac where the prompt actually shows). Milestone 0 checks this on a fresh user account; the
  spike Mac was already set to "always allow".

## 7. How far the principles are met

### P1

| During the first Cmd+V PasteBack… | |
|---|---|
| modifies, swallows or delays the event | Never (listen-only tap) |
| reads clipboard content, writes the clipboard | No |
| queries accessibility, posts events | No |
| does | Sets a state flag, copies a cached element reference and the pasteboard change count, enables the interceptor |

Background activity not tied to a paste: the observer tap sees every key press;
the change count is polled; on app activation accessibility is activated and a
focus observer registered. If milestone 0 fails, the fallback routes the first
press through an intercepting callback that returns it untouched.

Two situations in which a first press is not purely native, both by design:
in a frozen session a further V in the same hold is swallowed; and a first press
less than 300 ms after a cycling session can paste the older entry if the
restore has not finished (6.7 restores on Command-down to make this unlikely).

### P2

Guards, none of which read document content:

| Situation | Stopped by |
|---|---|
| Clipboard empty, files, unrecorded content, or changed since the first press | D3 |
| Only one history entry | D5 |
| Focus not in a text input (Finder, lists, page background, buttons) | D6 |
| The clipboard holds an image, other non-text, or blank text | D3 (not recorded) |
| Focus moved, by any means, since the first press | 6.3, D7 |
| Password fields | D2 (secure input), D6 |
| User released Command, pressed another key, or switched app while presses were queued or a check was running | 6.6, D1, D2, D9 |
| A missed Command-up (secure input, sleep, lock) leaving a session armed | 3 s expiry, D2 |
| Shift/Option leaking into the synthetic Cmd+Z (would be redo) | Explicit flags; modifier change ends the session |
| Wrong key code for Z under an unusual layout | 6.5 key resolution |

**What remains.** Without reading the document PasteBack cannot observe that a
paste really happened or what undo will remove. These pass every guard:

| # | Case | Consequence | Likelihood |
|---|---|---|---|
| R1 | A text control refuses a paste: read-only (unless the `AXValue` hardening works), digits-only, at its length limit, paste blocked by the page. Also mid-cycle: the older entry is refused, the text vanishes, the user presses again | Cmd+Z undoes the user's previous edit in that field | Plausible; a refused paste invites a second press |
| R2 | The app merges typing done just before the paste into the same undo step, or the paste interrupts an input-method composition | Cmd+Z removes that typing along with the paste | Unknown; not observed in the spikes; relevant for Chinese input |
| R3 | Terminals, including terminals embedded in editors (Cursor, VS Code, JetBrains): they report a text area but have no undo | Entries concatenate; a trailing newline runs the concatenated line as a shell command | Certain when cycling in a terminal |
| R4 | The app applies a paste asynchronously | Cmd+Z arrives first and undoes the previous edit | Low for text |
| R5 | The app turns the paste into something undo does not remove (a long paste becoming an attachment chip in chat apps), or records it as several undo steps (link → card) | Cmd+Z undoes earlier typing, or removes only part of the paste | App-specific; chat apps do this for long text |
| R6 | Cmd+Z is not "undo the last edit in this field" in that app | Whatever the app binds to Cmd+Z | Rare |
| R7 | The user presses Tab or Return in the ~70 ms between PasteBack's Cmd+Z and its Cmd+V | The older entry is pasted after that key (e.g. in the next field) | Rare |
| R8 | The target app is stalled for more than 300 ms | The queued paste reads the restored clipboard: the newest entry appears again | Rare; wrong result only |

P2 is therefore met as "PasteBack sends undo only when every content-free signal
says a text paste just happened in this text control", not as an absolute
guarantee. An absolute guarantee needs approach C (read the document) or
approach A (never undo).

### Decisions taken on the two open questions (2026-12-13)

1. **Terminals.** The built-in terminal rule of 6.5 is in. It closes R3 for the
   listed apps and for xterm-based embedded terminals; other embedded terminals
   (JetBrains) remain a limitation.
2. **Images.** History is text-only. Images are not recorded, so cycling never
   dead-ends on one; an image on the clipboard pastes natively.

## 8. Known limitations (for the README)

- Cycling works only in recognised text controls; elsewhere repeated Cmd+V is
  native. Canvas-drawn editors (Google Docs), games and custom-drawn apps are
  not recognised.
- R1–R8 above, in plain words.
- Chromium/Electron apps: accessibility is switched on in them; cycling is
  unavailable for 1–3 s after such an app first comes to the front.
- One cycling session per Command hold. After it ends, further V presses in the
  same hold paste the newest entry.
- Pausing more than 3 s between presses ends the session.
- Images are not kept in history. With an image on the clipboard, Cmd+V is
  native and cycling is unavailable.
- Terminals are excluded; embedded terminals that are not xterm-based are not
  detected (R3 applies there).
- After a cycling session the clipboard is restored by PasteBack; the source
  app's live copy state is gone, and other clipboard managers may record the
  restore.
- Remote desktops and VMs forward keys elsewhere; behaviour is undefined.
- Passwords copied to the clipboard stay in memory until they leave history or
  the app quits.

## 9. Performance budget

- Tap callbacks: inspect the event, update a few fields, return. No clipboard,
  accessibility or disk access in a callback.
- Idle: one integer read (the change count) per poll.
- Accessibility query at D6: up to about 20 ms in the spike; hard limit 100 ms.
- One step: about 70 ms plus checks. Snapshot budget 50 ms.
- If PasteBack hangs or crashes the system drops its taps and paste is native.

## 10. Implementation outline

*My calls:* MIT license. A Swift package with a core library (all logic that
needs no real system access) and an app executable, plus a script that assembles
and signs the `.app` with a fixed bundle identifier and a stable signing
identity (an Apple Development certificate or a documented self-signed one).
Ad-hoc signing is not acceptable: the Accessibility grant stops matching after
every rebuild. The README documents `tccutil reset Accessibility <bundle id>`
as the recovery step. Each component sits behind a small protocol so the core is
testable with fakes.

| Component | Responsibility |
|---|---|
| `HistoryStore` | Entries, dedupe, entry and byte limits |
| `ClipboardMonitor` | Polling, type filtering, performing snapshot and restore, self-write tracking |
| `PasteSession` | The state machine of 6.2–6.7, including when to snapshot and restore; injected clock, clipboard, key poster, focus inspector |
| `EventTaps` | Observer and interceptor taps on a dedicated thread |
| `KeyPoster` | Tagged synthetic Cmd+Z / Cmd+V |
| `FocusInspector` | D6/D7: focused element role, subrole, identity, with timeout; focus-generation observer |
| `AccessibilityActivator` | 6.5 activation on app activation and after a failed D6 |
| `KeyResolver` | Layout-aware key codes for V and Z |
| `MenuBarController`, `Permissions`, `LoginItem`, `Settings` | UI and persistence |

Build order:

| Milestone | Content | Done when |
|---|---|---|
| 0 | Throwaway checks: on-demand interceptor and tap ordering (6.2); focus-change notifications in Chrome/Electron, `AXValue`-settable, input-method composition, terminal detection (6.5); role reporting in Teams and Word; clipboard access on a fresh user account; Chrome after 2 idle minutes | Each result recorded and the design adjusted: two taps or fallback; each hardening in or out |
| 1 | Package skeleton, `HistoryStore` | Unit tests for limits, dedupe, trimming |
| 2 | `PasteSession` with fakes | Unit tests for every row of 6.3, every cell of the 6.4 outcome table, queue rules, expiry, snapshot and restore rules |
| 3 | `ClipboardMonitor`, `KeyPoster`, `KeyResolver`, `EventTaps` | Recording rules of 6.8 unit-tested; cycling works in TextEdit with D6/D7 stubbed to "yes" |
| 4 | `FocusInspector`, `AccessibilityActivator` | Cycling works in Chrome and an Electron app; native in Finder |
| 5 | Menu, settings, permission onboarding, login item | All menu items work; first run without permission is guided |
| 6 | Bundle script, README, manual checklist, CI | A stranger can build and run from the README |

### README requirements (from the owner)

- English. Tech-stack badges at the top (Swift, macOS 27+, license, CI).
- Mermaid diagrams: the decision flow of 6.4, and a sequence diagram of one step
  (user → PasteBack → target app → clipboard).
- How it works, build and install, granting Accessibility, compatibility table,
  known limitations (section 8), privacy statement (memory only, no network,
  passwords are captured, document content is never read).

### Testing

- Automated: `HistoryStore` and `PasteSession` as listed in milestones 1–2.
- Manual checklist before a release: TextEdit, Notes, Chrome (textarea and
  rich editor), Chrome after 2 idle minutes, an Electron app, Teams, Finder, a
  read-only field, a password field, a single history entry, an image on the
  clipboard, a terminal and an editor's embedded terminal,
  fast triple press, V auto-repeat, Command released mid-queue, both Command
  keys, a Dvorak layout, Chinese input mid-composition, copy during a session,
  paste again within 300 ms of a session, Enabled toggled mid-session, Excel
  cells restored after a session.

## 11. Left to the builder

- Names of types and files beyond the table above.
- Tap location, the tag value for synthetic events, how the permission grant is
  detected.
- Icon artwork (a template image is enough).
- CI details. Tuning of timing constants.
