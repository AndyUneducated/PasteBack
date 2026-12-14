# Manual checklist

Run before a release. Automated coverage: `swift test` (logic) and
`scripts/e2e.sh` (TextEdit and Chrome, marked ✅ below). Everything else needs a
person.

Setup: copy three different short texts, A then B then C.

| # | Where / what | Do | Expect |
|---|---|---|---|
| 1 ✅ | TextEdit | Hold Cmd, press V three times | C, then B, then A in place; one line of text at the end |
| 2 ✅ | TextEdit | Afterwards, single Cmd+V | C |
| 3 ✅ | TextEdit | Hold Cmd, press V six times | Stops on the oldest entry |
| 4 ✅ | Chrome `<textarea>` | Hold Cmd, V V V | A |
| 5 ✅ | Chrome read-only input, page background | Hold Cmd, V V | Native: no undo is sent |
| 6 | Notes | Hold Cmd, V V V | A |
| 7 | An Electron app (Cursor, VS Code, Slack, Claude) | Hold Cmd, V V V, at least 3 s after switching to it | A |
| 8 | Chrome after it sat idle in the foreground for 2 minutes | Hold Cmd, V V | B |
| 9 | Chrome rich editor (Gmail compose, Notion) | Hold Cmd, V V | B, nothing left over |
| 10 | Microsoft Teams, Word | Hold Cmd, V V | B in Teams (allow a few seconds after Teams first comes to the front). Word: either B, or native double paste. Never anything else removed |
| 11 | Finder file list | Hold Cmd, V V | Native |
| 12 | Terminal; an editor's built-in terminal | Hold Cmd, V V | Native double paste, no replacement |
| 13 | A password field | Hold Cmd, V V | Native |
| 14 | Only one text copied since launch (use Clear History, then copy once) | Hold Cmd, V V | Native double paste |
| 15 | An image or a file on the clipboard | Hold Cmd, V V | Native |
| 16 | Any text field | Hold Cmd, V, then hold V down (auto-repeat) | Native repeats |
| 17 | Any text field | Hold Cmd, V V, release, immediately Cmd+V | C |
| 18 | Any text field | Hold Cmd, V V, press an arrow key, V | Last V does nothing or pastes C; never B twice |
| 19 | Any text field | Hold Cmd, V, wait 4 s, V | Native paste (session expired) |
| 20 | Any text field | Hold Cmd, V V; then Cmd+Z | One undo removes B and brings C back; a second removes C |
| 21 | Both Command keys | Hold left Cmd, V, add right Cmd, release left, V | B, or native; never an unrelated undo |
| 22 | Dvorak, and "Dvorak – QWERTY ⌘" layouts | Hold Cmd, V V | B |
| 23 | Chinese / Japanese input method, text being composed | Cmd+V V | Note what happens; composition must not be lost |
| 24 | Excel or Numbers | Copy cells, paste them elsewhere twice with a cycling session in a text field in between | Cells still paste as cells |
| 25 | Menu | Toggle Enabled off mid-use | Cmd+V fully native; clipboard holds the latest copy |
| 26 | Menu | Change each limit; Clear History; Launch at Login on and off | Checkmarks follow; no crash |
| 27 | Fresh user account | First launch | Accessibility help window appears; app starts by itself once access is granted; note any clipboard prompt |
