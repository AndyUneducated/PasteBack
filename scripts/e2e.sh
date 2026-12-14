#!/bin/bash
# End-to-end check: drives real apps with synthetic key presses.
#
# It takes over the keyboard focus for about a minute, pastes test strings into
# a scratch TextEdit document and a scratch Chrome window, and replaces the
# clipboard (the previous plain text is put back at the end; other formats are
# not preserved). Run it only when you are not using the Mac.
#
# Needs: Accessibility permission for build/PasteBack.app and for the terminal
# running this script (System Events key presses).
#
#   E2E_EXPECT=native   expect PasteBack to be disabled: repeated paste is native
set -uo pipefail
cd "$(dirname "$0")/.."
APP="$PWD/build/PasteBack.app"
LOG="$(mktemp -t pasteback-e2e).log"
EXPECT="${E2E_EXPECT:-cycle}"
FAILED=0
SAVED="$(pbpaste 2>/dev/null || true)"

pass() { echo "  PASS  $1"; }
fail() { echo "  FAIL  $1"; FAILED=1; }
check() { if [ "$2" == "$3" ]; then pass "$1"; else fail "$1 — expected '$3', got '${2:0:60}'"; fi; }
logcount() { grep -c "$1" "$LOG" || true; }

cleanup() {
  pkill -f "$APP/Contents/MacOS/PasteBack" 2>/dev/null
  printf '%s' "$SAVED" | pbcopy
}
trap cleanup EXIT

seed() { for t in E2E-AAA E2E-BBB E2E-CCC; do printf '%s' "$t" | pbcopy; sleep 0.6; done; }

# Holds Command and presses V $1 times, 250 ms apart, if $2 is frontmost.
presses() {
  osascript <<OSA
tell application "System Events"
  if name of (first process whose frontmost is true) is "$2" then
    key down command
    delay 0.15
    repeat $1 times
      key code 9
      delay 0.25
    end repeat
    key up command
    return "sent"
  end if
  key up command
  return "wrong app"
end tell
OSA
}

pkill -f "$APP/Contents/MacOS/PasteBack" 2>/dev/null
printf 'E2E-SEED' | pbcopy   # becomes the oldest history entry when the app starts
open -n "$APP" --args --debug-log "$LOG" ${E2E_APP_ARGS:-}
sleep 2
if [ "$EXPECT" == "cycle" ] && ! grep -q started "$LOG"; then
  echo "PasteBack did not start (Accessibility permission missing?). Log: $LOG"; exit 2
fi

echo "TextEdit"
seed
osascript -e 'tell application "TextEdit"' -e 'activate' -e 'make new document' -e 'end tell' >/dev/null
sleep 2
check "keys sent" "$(presses 3 TextEdit)" "sent"
sleep 1
DOC="$(osascript -e 'tell application "TextEdit" to get text of front document')"
if [ "$EXPECT" == "cycle" ]; then
  check "three presses leave the oldest entry" "$DOC" "E2E-AAA"
  check "clipboard restored to the newest entry" "$(pbpaste)" "E2E-CCC"
  presses 1 TextEdit >/dev/null; sleep 0.6
  check "a single paste afterwards is the newest entry" \
    "$(osascript -e 'tell application "TextEdit" to get text of front document')" "E2E-AAAE2E-CCC"
  presses 5 TextEdit >/dev/null; sleep 1.2
  check "pressing past the oldest entry stays on the oldest" \
    "$(osascript -e 'tell application "TextEdit" to get text of front document')" "E2E-AAAE2E-CCCE2E-SEED"
else
  check "three presses paste natively three times" "$DOC" "E2E-CCCE2E-CCCE2E-CCC"
  check "no undo was posted" "$(logcount 'post undo')" "0"
fi
osascript -e 'tell application "TextEdit" to close front document saving no' >/dev/null

if [ "$EXPECT" == "cycle" ] && [ -d "/Applications/Google Chrome.app" ]; then
  echo "Chrome"
  PAGE="$(mktemp -t pasteback-e2e).html"
  cat > "$PAGE" <<'HTML'
<title>empty</title>
<textarea id="a" autofocus rows="4" cols="40" oninput="document.title='ta:'+this.value"></textarea>
<input id="ro" readonly value="read only" onfocus="document.title='readonly'">
<div id="bg" tabindex="0" onfocus="document.title='background'">not a text control</div>
HTML
  osascript -e 'tell application "Google Chrome"' -e 'activate' -e 'set w to make new window' \
            -e "set URL of active tab of w to \"file://$PAGE\"" -e 'end tell' >/dev/null
  sleep 4   # page load plus accessibility warm-up
  seed
  BEFORE=$(logcount 'post undo')
  presses 3 "Google Chrome" >/dev/null; sleep 1
  check "textarea: three presses leave the oldest entry" \
    "$(osascript -e 'tell application "Google Chrome" to get title of active tab of front window')" "ta:E2E-AAA"

  osascript -e 'tell application "System Events" to key code 48' >/dev/null; sleep 0.8   # Tab to the read-only input
  BEFORE=$(logcount 'post undo')
  presses 2 "Google Chrome" >/dev/null; sleep 1
  check "read-only input: no undo posted" "$(( $(logcount 'post undo') - BEFORE ))" "0"

  osascript -e 'tell application "System Events" to key code 48' >/dev/null; sleep 0.8   # Tab to a non-text element
  BEFORE=$(logcount 'post undo')
  presses 2 "Google Chrome" >/dev/null; sleep 1
  check "non-text element: no undo posted" "$(( $(logcount 'post undo') - BEFORE ))" "0"
  osascript -e 'tell application "Google Chrome" to close front window' >/dev/null
  rm -f "$PAGE"
fi

echo "log: $LOG"
[ $FAILED -eq 0 ] && echo "E2E PASSED" || echo "E2E FAILED"
exit $FAILED
