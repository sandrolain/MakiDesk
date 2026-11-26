#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-debug}"
APP="$ROOT/dist/MakiDeskBLE.app"

swift build --package-path "$ROOT/BLE" -c "$CONFIG"
BIN_DIR="$(swift build --package-path "$ROOT/BLE" -c "$CONFIG" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/MakiDeskBLE" "$APP/Contents/MacOS/MakiDeskBLE"
cp "$ROOT/BLE/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcons/Bluetooth.png" "$APP/Contents/Resources/Bluetooth.png"
plutil -extract NSBluetoothAlwaysUsageDescription raw "$APP/Contents/Info.plist" >/dev/null
if [ -f "$ROOT/Resources/AppIcons/Bluetooth.icns" ]; then
  cp "$ROOT/Resources/AppIcons/Bluetooth.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

codesign --force --sign - "$APP" >/dev/null 2>&1
echo "$APP"
