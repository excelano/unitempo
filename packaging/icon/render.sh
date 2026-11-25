#!/usr/bin/env bash
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
app="$here/../../app"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

square() {
  rsvg-convert -w "$2" -h "$2" "$here/$1" -o "$3"
}

desktop() {
  local size=$2 inner radius
  inner=$(( size - 2 * ((size * 6 + 50) / 100) ))
  radius=$(( (inner * 22 + 50) / 100 ))
  rsvg-convert -w "$inner" -h "$inner" "$here/$1" -o "$tmp/inner.png"
  magick "$tmp/inner.png" \
    \( -size "${inner}x${inner}" xc:none -fill white \
       -draw "roundrectangle 0,0 $((inner - 1)),$((inner - 1)) $radius,$radius" \) \
    -alpha set -compose DstIn -composite -compose Over \
    -background none -gravity center -extent "${size}x${size}" -define png:exclude-chunks=date,time "PNG32:$3"
}

mkdir -p "$app/linux/icons"
sed 's|<rect width="1024" height="1024" fill="url(#g)"/>|<rect width="1024" height="1024" rx="229" fill="url(#g)"/>|' \
  "$here/unitempo.svg" > "$app/linux/icons/com.excelano.unitempo.svg"
grep -q 'rx="229"' "$app/linux/icons/com.excelano.unitempo.svg"
square ../../app/linux/icons/com.excelano.unitempo.svg 256 "$app/linux/icons/com.excelano.unitempo.png"

for size in 16 24; do desktop unitempo-small.svg $size "$tmp/ico-$size.png"; done
for size in 32 48 64 256; do desktop unitempo.svg $size "$tmp/ico-$size.png"; done
magick "$tmp"/ico-{16,24,32,48,64,256}.png "$app/windows/runner/resources/app_icon.ico"

res="$app/android/app/src/main/res"
for pair in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  square unitempo.svg "${pair#*:}" "$res/mipmap-${pair%:*}/ic_launcher.png"
done
mkdir -p "$res/drawable-nodpi"
square unitempo-foreground.svg 432 "$res/drawable-nodpi/ic_launcher_foreground.png"
sed 's/#F5B841/#F3F6FA/' "$here/unitempo-foreground.svg" > "$tmp/mono.svg"
rsvg-convert -w 432 -h 432 "$tmp/mono.svg" -o "$res/drawable-nodpi/ic_launcher_monochrome.png"

