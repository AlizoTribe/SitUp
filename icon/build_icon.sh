#!/bin/bash
# Renders the icon and packs it into Resources/AppIcon.icns
set -euo pipefail
cd "$(dirname "$0")/.."
swift icon/make_icon.swift icon/AppIcon.png
SET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s icon/AppIcon.png --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) icon/AppIcon.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
echo "Built Resources/AppIcon.icns"
