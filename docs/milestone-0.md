# Milestone 0 — results of the throwaway checks

Run on macOS 27.2.1 on 2026-12-13 with a throwaway probe (not in this repository).

| Question | Result | Decision |
|---|---|---|
| Listen-only observer + on-demand interceptor (design 6.2) | The interceptor never received the first V. Enabled from the observer callback, it caught a second V 60 ms later and a third 150 ms after that. Only the first paste reached TextEdit. | Two taps. No fallback needed. |
| Tap ordering | With the interceptor created first and the observer last, the observer is called first for each event and therefore also sees the events the interceptor then swallows. With the other order the observer never sees them. | Create the interceptor first. A press counts as missed if the interceptor has not reported it 30 ms after the observer saw it. |
| Focus-change notifications | Delivered by TextEdit and by Chrome (Tab between fields). But TextEdit also posts `AXFocusedUIElementChanged` right after a paste, with focus unchanged. | A notification must not end a session. Instead the inspector caches the focused element on each notification; the first press copies that reference; D7 requires the element queried at D6 to be the same element. No cached element means D7 applies to later steps only. |
| `AXValue` settable | Editable fields report settable in TextEdit, Chrome and Electron; a `readonly` input in Chrome reports not settable. | Hardening adopted: D6 requires it. |
| Chrome field roles | `<textarea>` and `contenteditable`: `AXTextArea`. `<input readonly>`: `AXTextField`, not settable. `<input type=number>`: `AXIncrementor` (not whitelisted). | Whitelist as designed. |
| Microsoft Teams | With its window open and frontmost for 16 s, no focused element was reported, also not by its WebView helper processes (they reject `AXManualAccessibility`). | Not recognised: repeated Cmd+V is native in Teams. Listed as a limitation. |
| Embedded terminal (`xterm` class) | Not verified: the editor could not be driven into its terminal safely. | Rule kept; it is harmless when it does not match. Limitation stays listed. |
| Word, a fresh user account, input-method composition, Chrome after idle | Not verified. | Listed in the manual checklist. |
