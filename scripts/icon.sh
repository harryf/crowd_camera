#!/bin/sh
# Draws the app icon: a camera whose lens is the round IN YOUR FACE logo.
#   scripts/icon.sh <logo.png>     a square picture of the round logo
# Needs ImageMagick (magick). Writes the 1024 px icon into the asset catalog.
set -e
cd "$(dirname "$0")/.."
LOGO="$1"
if [ -z "$LOGO" ] || [ ! -f "$LOGO" ]; then
  echo "Give the round logo as a square PNG: scripts/icon.sh <logo.png>" >&2
  exit 1
fi
OUT="App/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
WORK="$(mktemp -d)"
trap 'rm -r "$WORK"' EXIT

# The logo cut to a circle, 404 px across.
magick "$LOGO" -resize 404x404^ -gravity center -extent 404x404 \
  \( -size 404x404 xc:black -fill white -draw "circle 202,202 202,1" \) \
  -alpha off -compose CopyOpacity -composite "$WORK/lens.png"

magick -size 1024x1024 gradient:'#2A2A2D'-'#0F0F10' \
  \( -size 1024x1024 xc:none -fill '#000000' \
     -draw "roundrectangle 104,312 920,812 96,96" -blur 0x18 -channel A -evaluate multiply 0.55 +channel \) \
  -compose over -composite \
  -fill '#FFF3E0' -draw "roundrectangle 352,196 672,340 44,44" \
  -fill '#FFF3E0' -draw "roundrectangle 104,288 920,788 96,96" \
  -fill '#E9DCC6' -draw "roundrectangle 104,676 920,788 96,96" \
  -fill '#FFF3E0' -draw "rectangle 104,640 920,700" \
  -fill '#FFD54F' -draw "roundrectangle 742,340 842,392 18,18" \
  -fill '#E53935' -draw "circle 206,366 206,392" \
  -fill '#0F0F10' -draw "circle 512,538 512,304" \
  -fill '#FFD54F' -draw "circle 512,538 512,324" \
  -fill '#0F0F10' -draw "circle 512,538 512,332" \
  "$WORK/lens.png" -gravity northwest -geometry +310+336 -compose over -composite \
  -alpha off "$OUT"
echo "$OUT"
