<img src="docs/icon.png" width="128" alt="PasteBack icon" align="right">

# PasteBack

[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://www.swift.org)
[![macOS 27+](https://img.shields.io/badge/macOS-27%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![AppKit](https://img.shields.io/badge/UI-AppKit-1575F9)](https://developer.apple.com/documentation/appkit)
[![No dependencies](https://img.shields.io/badge/dependencies-none-brightgreen)](Package.swift)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![CI](https://github.com/AndyUneducated/PasteBack/actions/workflows/ci.yml/badge.svg)](https://github.com/AndyUneducated/PasteBack/actions/workflows/ci.yml)

Clipboard history for macOS with no window and no new shortcut.

Paste with **Cmd+V** as always. If that was not the text you wanted, keep
holding **Cmd** and press **V** again: what you just pasted is replaced, in
place, by the previous thing you copied. Press again to go further back.

```
copied earlier:  A, then B, then C

hold Cmd
  V   →  C          (the normal paste, untouched)
  V   →  B          (C is replaced)
  V   →  A          (B is replaced)
release Cmd         (the clipboard still holds C)
```

## Status

Early. The logic is covered by unit tests and an end-to-end script that drives
TextEdit and Chrome; everything else in the [manual checklist](docs/manual-checklist.md)
has not been walked through yet. See [Limitations](#limitations) before relying on it.

## How it works

PasteBack is a menu bar app. It keeps the last few **text** copies in memory and
watches the keyboard.

- The **first Cmd+V** of a Command hold is the system's paste. PasteBack only
  listens; it cannot change or delay it.
- A **later V in the same hold** is intercepted. If every check below passes,
  PasteBack sends **Cmd+Z** (undo the paste), puts the older entry on the
  clipboard, and sends **Cmd+V**. If a check fails before anything was replaced,
  the press becomes the ordinary repeated paste it would be without PasteBack.
  If it fails after a replacement, further presses in that hold do nothing.
- When you let go, the clipboard is put back exactly as it was.

PasteBack **never reads your documents**: not the text, not the caret position.
It decides using only the clipboard, key and mouse events, and the *type* of the
focused control.

```mermaid
flowchart TD
    A[Cmd+V pressed] --> B{First V in this Cmd hold?}
    B -- yes --> N[Native paste. PasteBack only takes note]
    B -- no --> C{Cmd still held, same app, nothing else pressed?}
    C -- no --> X[Stand aside]
    C -- yes --> D{Clipboard unchanged and holds recorded text?}
    D -- no --> X
    D -- yes --> E{An older entry exists?}
    E -- no --> X
    E -- yes --> F{Focus in an editable text control, same one as before, not a terminal?}
    F -- no --> X
    F -- yes --> R[Cmd+Z, put older entry on clipboard, Cmd+V]
```

One replacement, start to finish:

```mermaid
sequenceDiagram
    actor User
    participant PB as PasteBack
    participant CB as Clipboard
    participant App as Front app
    User->>App: Cmd+V (native, PasteBack listens only)
    App->>CB: read C
    User->>PB: V again, Cmd still held (intercepted)
    PB->>PB: checks pass
    PB->>CB: snapshot current content
    PB->>App: Cmd+Z
    PB->>CB: write B (marked transient)
    PB->>App: Cmd+V
    App->>CB: read B
    User->>PB: release Cmd
    PB->>CB: restore snapshot (300 ms later)
```

The full reasoning, including every rule and what was tested, is in
[docs/design.md](docs/design.md) and [docs/milestone-0.md](docs/milestone-0.md).

## Download

Requires macOS 27 on Apple silicon.

1. Download `PasteBack-<version>.zip` from the
   [latest release](https://github.com/AndyUneducated/PasteBack/releases/latest), unzip it,
   and move `PasteBack.app` to `/Applications`.
2. Open it. The download is not notarised by Apple, so macOS blocks the first
   launch: go to **System Settings › Privacy & Security**, scroll down, and click
   **Open Anyway** next to the PasteBack message. (Or, in Terminal:
   `xattr -d com.apple.quarantine /Applications/PasteBack.app`.)
3. Grant **Accessibility** access when PasteBack asks (System Settings › Privacy &
   Security › Accessibility). It starts working by itself once access is granted.

After updating to a newer release, switch PasteBack off and on again in the
Accessibility list: macOS ties the permission to the exact build.

## Build from source

Requirements: macOS 27, Xcode with the Swift 6 toolchain, and a code-signing
identity (see [Signing](#signing)).

```bash
git clone https://github.com/AndyUneducated/PasteBack.git
cd PasteBack
swift test
scripts/build-app.sh
cp -R build/PasteBack.app /Applications/
open /Applications/PasteBack.app
```

`scripts/release.sh <version>` builds the ad-hoc signed archive published under
Releases.

On first launch PasteBack asks for **Accessibility** access (System Settings ›
Privacy & Security › Accessibility). It needs it to see Cmd+V and to send the
undo and paste keys. It starts working by itself once access is granted.

### Signing

macOS ties the Accessibility permission to the app's signature. An ad-hoc
signature changes with every build, and the permission silently stops applying.
So for a build you keep rebuilding, the build script uses the first *Apple
Development* identity in your keychain, or the one named in
`PASTEBACK_SIGN_IDENTITY` (a self-signed code-signing certificate works too).

If the permission gets stuck after changing identities:

```bash
tccutil reset Accessibility io.github.andyuneducated.PasteBack
```

## Menu

| Item | |
|---|---|
| Enabled | Off: PasteBack stops watching the keyboard, the clipboard and focus; Cmd+V is entirely native |
| History Size | 5 / 10 / **20** / 50 / 100 entries |
| Max Item Size | 1 / 5 / **20** / 50 / 100 MB; larger copies are not recorded |
| Max Total Size | 50 / 100 / **200** / 500 MB / 1 GB; oldest entries are dropped first |
| Clear History | |
| Launch at Login | Off by default |

## Compatibility

Only what has actually been checked on macOS 27.2.

| App | Result | How checked |
|---|---|---|
| TextEdit | Works | Automated (`scripts/e2e.sh`) |
| Google Chrome, `<textarea>` | Works | Automated |
| Google Chrome, read-only input and non-text elements | Stands aside, no undo sent | Automated |
| Apple Notes | Works | Driven with synthetic key presses, once |
| Safari, `<textarea>` | Works | Driven with synthetic key presses, once |
| Claude desktop (Electron) | Works | Driven with synthetic key presses, once |
| Terminal | Stands aside (excluded on purpose): native repeated paste | Driven with synthetic key presses, once |
| Finder | Stands aside: native paste | Driven with synthetic key presses, once |
| Microsoft Teams | Works | Driven with synthetic key presses, twice, in an empty compose box |

## Limitations

PasteBack cannot see whether a paste really happened or what an undo will
remove, because it does not read documents. Its checks rule out the common ways
this goes wrong, not all of them.

- **A field that refuses the paste** (digits only, at its length limit, paste
  blocked by the page): pressing V again sends an undo that removes your
  previous edit in that field.
- **Long pastes that become attachments** in chat apps: undo may remove typing
  instead of the attachment.
- **Typing immediately before pasting**, or pasting while an input method is
  still composing: some apps merge that into one undo step, so it is removed
  along with the paste. Not verified either way.
- **Terminals** are excluded, but a terminal embedded in another app is only
  detected when it is xterm.js based, and that detection is unverified.
- **Apps that are not recognised** (Google Docs' canvas, games): nothing breaks, cycling just does not happen.
- **Chromium and Electron apps** are asked to expose accessibility information
  while PasteBack runs, as a screen reader would; this costs them some work.
  An app that rejects the Electron switch and reports no focused element
  (Microsoft Teams) gets `AXEnhancedUserInterface` instead, which some window
  managers handle poorly: resizing that app's windows may be slow or jumpy.
  Cycling is unavailable for a few seconds after such an app first comes to
  the front.
- **Text only.** Images and files are not kept; with one on the clipboard,
  Cmd+V is native.
- Rich content is stored as text, RTF and HTML; app-private formats (spreadsheet
  formulas) are not kept for older entries. The newest copy is always pasted
  natively, so it loses nothing.
- One cycling session per Command hold; pausing more than 3 seconds ends it.
- Assumes Cmd+Z is undo and Cmd+V is paste in the front app.

## Privacy

- History is kept in memory only and is gone when PasteBack quits.
- No network access. Nothing is written to disk except the menu settings.
- **Passwords you copy are recorded like any other text** until they leave the
  history or you quit, unless the password manager marks them as transient.
- Document content is never read.

## Development

```bash
swift test          # unit tests
scripts/e2e.sh      # drives TextEdit and Chrome with real key presses; takes over the keyboard for a minute
```

```
scripts/make-icon.swift draws the app icon; Resources/AppIcon.icns is its output
Sources/PasteBackCore   pure logic: history, the paste-session state machine, rules
Sources/PasteBack       the app: event taps, clipboard, accessibility, menu
```

## License

[MIT](LICENSE)
