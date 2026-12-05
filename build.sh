#!/bin/bash
# Builds SitUp.app into ./build
set -euo pipefail
cd "$(dirname "$0")"

APP="build/SitUp.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
swiftc -O -swift-version 5 Sources/*.swift -o "$APP/Contents/MacOS/SitUp"
codesign --force --sign - "$APP"
echo "Built $APP"
