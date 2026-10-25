#!/bin/bash
# WhalePet macOS installer: compile -> build WhalePet.app -> launch
# Usage: unzip, then double-click install.command
set -e
cd "$(dirname "$0")"

if ! command -v swiftc >/dev/null 2>&1; then
  osascript -e 'display dialog "First run needs Apple Xcode Command Line Tools.\n\nClick OK to open the installer (about 10 min), then double-click install.command again." with title "WhalePet" buttons {"OK"} default button 1' >/dev/null 2>&1 || true
  xcode-select --install >/dev/null 2>&1 || true
  exit 0
fi

echo "Compiling (about half a minute)..."
mkdir -p build
swiftc -O whale-mac.swift -o build/whale-pet-mac

APP=WhalePet.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/"
cp build/whale-pet-mac "$APP/Contents/MacOS/"
for f in whale.png rua.gif Ya1.wav Ya2.wav D1.wav D2.wav; do
  [ -f "$f" ] && cp "$f" "$APP/Contents/Resources/"
done

# ad-hoc sign locally
codesign --force -s - "$APP" >/dev/null 2>&1 || true

osascript -e 'display dialog "WhalePet is ready.\n\nIt has been launched. Double-click WhalePet.app from now on.\n\nTo start at login: System Settings -> General -> Login Items." with title "WhalePet" buttons {"OK"} default button 1' >/dev/null 2>&1 || true
open "$APP"
echo "Done. WhalePet.app launched."
