#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-debug}"
APP="$ROOT/dist/MakiDeskHomebrew.app"

swift build --package-path "$ROOT/Homebrew" -c "$CONFIG"
BIN_DIR="$(swift build --package-path "$ROOT/Homebrew" -c "$CONFIG" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/MakiDeskHomebrew" "$APP/Contents/MacOS/MakiDeskHomebrew"
cp "$ROOT/Homebrew/Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -f "$ROOT/Resources/AppIcons/Homebrew.icns" ]; then
  cp "$ROOT/Resources/AppIcons/Homebrew.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

codesign --force --sign - "$APP" >/dev/null 2>&1
echo "$APP"
