#!/bin/bash
# Builds SitUp, installs it to ~/Applications, turns on start-at-login and launches it.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
DEST="$HOME/Applications/SitUp.app"
pkill -f "SitUp.app/Contents/MacOS/SitUp" 2>/dev/null || true
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R build/SitUp.app "$DEST"
"$DEST/Contents/MacOS/SitUp" --set-login on || true
open "$DEST"
echo "Installed to $DEST"
