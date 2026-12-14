#!/bin/zsh
# Builds resources/AppIcon.icns from resources/AppIcon.svg (64 px and up) and
# resources/AppIcon-small.svg (16 and 32 px). Needs only macOS tools: Quick Look renders
# the SVG (it fills the corners), icon-mask.swift cuts the icon plate out and adds its
# shadow, sips scales, iconutil packs.
set -euo pipefail
cd "${0:A:h}/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
for name in AppIcon AppIcon-small; do
  qlmanage -t -s 1024 -o "$WORK" "resources/$name.svg" >/dev/null 2>&1
  swift scripts/icon-mask.swift "$WORK/$name.svg.png" "$WORK/$name-1024.png"
done
SET="$WORK/AppIcon.iconset"
mkdir "$SET"
scale() { sips -z "$2" "$2" "$WORK/$1-1024.png" --out "$SET/$3" >/dev/null }
scale AppIcon-small 16 icon_16x16.png
scale AppIcon-small 32 icon_16x16@2x.png
scale AppIcon-small 32 icon_32x32.png
scale AppIcon 64 icon_32x32@2x.png
scale AppIcon 128 icon_128x128.png
scale AppIcon 256 icon_128x128@2x.png
scale AppIcon 256 icon_256x256.png
scale AppIcon 512 icon_256x256@2x.png
scale AppIcon 512 icon_512x512.png
cp "$WORK/AppIcon-1024.png" "$SET/icon_512x512@2x.png"
iconutil -c icns "$SET" -o resources/AppIcon.icns
echo "wrote resources/AppIcon.icns"
