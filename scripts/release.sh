#!/bin/bash
# Builds the downloadable release archive: dist/PasteBack-<version>.zip
#
# The app is signed ad-hoc, so the archive carries no personal signing identity.
# It is not notarised (that needs a paid Apple Developer ID), so macOS asks the
# user to confirm the first launch; the release notes explain how.
#
# Usage: scripts/release.sh <version>      e.g. scripts/release.sh 0.1.0
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:?usage: scripts/release.sh <version>}"

rm -rf dist
PASTEBACK_OUT=dist PASTEBACK_VERSION="$VERSION" PASTEBACK_SIGN_IDENTITY=- scripts/build-app.sh
codesign --verify --strict dist/PasteBack.app
ZIP="dist/PasteBack-$VERSION.zip"
ditto -c -k --keepParent dist/PasteBack.app "$ZIP"
shasum -a 256 "$ZIP" | tee "$ZIP.sha256"
