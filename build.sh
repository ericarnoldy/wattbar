#!/bin/bash
# Builds build/WattBar.app from main.swift, plus build/WattBar.zip for sharing.
# Needs Xcode or its command line tools. The app runs on Apple Silicon Macs with macOS 14 or later.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/WattBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 main.swift -o "$APP/Contents/MacOS/WattBar"
codesign --force --sign - "$APP"

# ditto keeps the app bundle and its signature intact inside the zip.
rm -f build/WattBar.zip
ditto -c -k --keepParent "$APP" build/WattBar.zip
echo "Built $APP and build/WattBar.zip"
