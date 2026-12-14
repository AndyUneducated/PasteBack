#!/bin/bash
# Builds build/PasteBack.app from the Swift package and signs it.
#
# The app must be signed with a stable identity: macOS ties the Accessibility
# permission to the signature, and an ad-hoc signature changes on every build.
#
#   PASTEBACK_SIGN_IDENTITY  identity name or hash (default: first "Apple Development" identity).
#                            "-" signs ad-hoc: fine for a build that is distributed as-is
#                            (scripts/release.sh), wrong for a build you keep rebuilding.
#   PASTEBACK_BUNDLE_ID      bundle identifier (default: io.github.andyuneducated.PasteBack)
#   PASTEBACK_OUT            output directory (default: build)
#   PASTEBACK_VERSION        version string (default: 0.1.1)
set -euo pipefail
cd "$(dirname "$0")/.."

BUNDLE_ID="${PASTEBACK_BUNDLE_ID:-io.github.andyuneducated.PasteBack}"
VERSION="${PASTEBACK_VERSION:-0.1.1}"
IDENTITY="${PASTEBACK_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
if [ -z "$IDENTITY" ]; then
  echo "error: no signing identity found. Set PASTEBACK_SIGN_IDENTITY (see README, 'Signing')." >&2
  exit 1
fi

swift build -c release
APP="${PASTEBACK_OUT:-build}/PasteBack.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/PasteBack" "$APP/Contents/MacOS/PasteBack"
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>PasteBack</string>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleName</key><string>PasteBack</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict>
</plist>
PLIST
codesign --force --options runtime -s "$IDENTITY" "$APP"
echo "Built $APP ($BUNDLE_ID)"
