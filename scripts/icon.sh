#!/bin/sh
# Draws the app icon: the whole icon is the face of a camera. A ribbed flash
# top left, a viewfinder top right, and one large lens whose inside is the
# round IN YOUR FACE logo under a sheet of glass.
#   scripts/icon.sh <logo.png>     a square picture of the round logo, 1000 px or more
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
CX=512; CY=584          # middle of the lens
R=284                   # the logo's radius

# The body: soft black, brushed sideways, lighter top band with a seam.
magick -size 1024x1024 gradient:'#2B2B2E'-'#0B0B0C' \
  \( -size 1324x1024 xc:gray50 +noise Gaussian -colorspace Gray -motion-blur 0x40+0 -level 30%,70% \
     -gravity center -crop 1024x1024+0+0 +repage \) \
  -compose softlight -composite \
  \( -size 1024x300 gradient:'#FFFFFF1A'-'#FFFFFF06' \) -gravity north -compose over -composite \
  -gravity northwest \
  -fill '#00000099' -draw "rectangle 0,300 1024,305" \
  -fill '#FFFFFF1C' -draw "rectangle 0,306 1024,308" \
  "$WORK/body.png"

# Flash: a bezel, a warm pane, ribs, and a glow around it.
magick -size 1024x1024 xc:none \
  -fill '#FFF3E0' -draw "roundrectangle 70,62 270,172 20,20" -blur 0x26 \
  -channel A -evaluate multiply 0.38 +channel "$WORK/glow.png"
magick -size 176x86 gradient:'#FFFFFF'-'#F2DDB4' "$WORK/pane.png"
RIBS=""
x=10
while [ $x -lt 170 ]; do RIBS="$RIBS rectangle $x,6 $((x + 4)),80"; x=$((x + 13)); done
magick "$WORK/pane.png" -fill '#7A6A4C99' -draw "$RIBS" \
  \( -size 176x86 xc:black -fill white -draw "roundrectangle 0,0 175,85 12,12" \) \
  -alpha off -compose CopyOpacity -composite "$WORK/flash.png"

# Viewfinder: a dark window with a slanted shine.
magick -size 152x90 gradient:'#3A4660'-'#0B0D14' \
  \( -size 172x104 xc:none -fill '#FFFFFF30' -draw "polygon 0,0 86,0 36,90 0,90" \) -compose over -composite \
  \( -size 152x90 xc:black -fill white -draw "roundrectangle 0,0 151,89 12,12" \) \
  -alpha off -compose CopyOpacity -composite "$WORK/finder.png"

# The logo cut round.
D=$((R * 2))
magick "$LOGO" -resize ${D}x${D}^ -gravity center -extent ${D}x${D} \
  \( -size ${D}x${D} xc:black -fill white -draw "circle $R,$R $R,1" \) \
  -alpha off -compose CopyOpacity -composite "$WORK/logo.png"

# Glass over the logo: darker toward the rim, a bright crescent top left,
# a faint one bottom right.
magick -size ${D}x${D} radial-gradient:'#00000000'-'#000000B0' \
  \( -size ${D}x${D} xc:none -fill '#FFFFFF' -draw "ellipse $((R - 62)),$((R - 86)) $((R - 58)),$((R - 86)) 0,360" \
     \( -size ${D}x${D} xc:none -fill '#FFFFFF' -draw "ellipse $((R - 18)),$((R - 28)) $((R - 28)),$((R - 58)) 0,360" \) \
     -compose DstOut -composite -blur 0x9 -channel A -evaluate multiply 0.6 +channel \) -compose over -composite \
  \( -size ${D}x${D} xc:none -fill '#FFFFFF' -draw "ellipse $((R + 106)),$((R + 118)) 56,36 0,360" \
     -blur 0x20 -channel A -evaluate multiply 0.16 +channel \) -compose over -composite \
  \( -size ${D}x${D} xc:none -fill white -draw "circle $R,$R $R,1" \) \
  -compose DstIn -composite "$WORK/glass.png"

magick "$WORK/body.png" \
  "$WORK/glow.png" -compose over -composite \
  -fill '#0A0A0B' -draw "roundrectangle 70,62 270,172 20,20" \
  "$WORK/flash.png" -gravity northwest -geometry +82+74 -compose over -composite \
  -fill '#0A0A0B' -draw "roundrectangle 756,50 958,184 26,26" \
  -fill '#3C3C40' -draw "roundrectangle 762,56 952,178 22,22" \
  -fill '#0A0A0B' -draw "roundrectangle 774,68 940,166 16,16" \
  "$WORK/finder.png" -gravity northwest -geometry +781+72 -compose over -composite \
  \( -size 1024x1024 xc:none -fill '#000000' -draw "circle $CX,$((CY + 14)) $CX,$((CY - 412))" -blur 0x22 \
     -channel A -evaluate multiply 0.7 +channel \) -compose over -composite \
  -fill '#0C0C0D' -draw "circle $CX,$CY $CX,$((CY - 414))" \
  \( -size 1024x1024 gradient:'#6A6A70'-'#1C1C1F' \
     \( -size 1024x1024 xc:black -fill white -draw "circle $CX,$CY $CX,$((CY - 404))" \) \
     -alpha off -compose CopyOpacity -composite \) -compose over -composite \
  \( -size 1024x1024 gradient:'#141416'-'#3E3E43' \
     \( -size 1024x1024 xc:black -fill white -draw "circle $CX,$CY $CX,$((CY - 372))" \) \
     -alpha off -compose CopyOpacity -composite \) -compose over -composite \
  -fill '#070708' -draw "circle $CX,$CY $CX,$((CY - 330))" \
  -fill '#2A2A2E' -draw "circle $CX,$CY $CX,$((CY - 302))" \
  -fill '#070708' -draw "circle $CX,$CY $CX,$((CY - 295))" \
  "$WORK/logo.png" -gravity northwest -geometry +$((CX - R))+$((CY - R)) -compose over -composite \
  "$WORK/glass.png" -gravity northwest -geometry +$((CX - R))+$((CY - R)) -compose over -composite \
  -alpha off "$OUT"
echo "$OUT"
