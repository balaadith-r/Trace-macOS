#!/bin/bash
# Builds Trace.app into ./build without Xcode (Command Line Tools only).
# Usage: ./build.sh [release|debug]   (default: release)
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${1:-release}"
APP="build/Trace.app"
IDENTITY="Trace Self-Signed"

echo "▸ Compiling ($CONFIG)…"
swift build -c "$CONFIG" --product Trace
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

echo "▸ Assembling $APP…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Trace" "$APP/Contents/MacOS/Trace"
cp Packaging/Info.plist "$APP/Contents/Info.plist"
plutil -lint -s "$APP/Contents/Info.plist"

echo "▸ Signing…"
if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
    codesign --force --sign "$IDENTITY" "$APP"
    echo "  signed with \"$IDENTITY\" (permissions survive rebuilds)"
else
    codesign --force --sign - "$APP"
    echo "  ⚠ ad-hoc signed: run scripts/create-signing-cert.sh once so macOS"
    echo "    stops re-asking for camera permission after every build"
fi

echo "✓ Built $APP"
