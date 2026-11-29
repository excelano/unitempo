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

ios="$app/ios/Runner/Assets.xcassets/AppIcon.appiconset"
rm -f "$ios"/*.png
rsvg-convert -w 1024 -h 1024 "$here/unitempo.svg" -o "$tmp/ios.png"
magick "$tmp/ios.png" -background white -alpha remove -alpha off -define png:exclude-chunks=date,time "PNG24:$ios/icon.png"
cat > "$ios/Contents.json" <<'JSON'
{
  "images" : [
    {
      "filename" : "icon.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

win="$here/../windows/assets"
rm -rf "$win"
mkdir -p "$win"
placed() {
  desktop "$1" "$2" "$tmp/placed.png"
  magick "$tmp/placed.png" -background none -gravity center -extent "${3}x${4}" -define png:exclude-chunks=date,time "PNG32:$5"
}
for scale in 100 125 150 200 400; do
  s() { echo $(( ($1 * scale + 50) / 100 )); }
  placed unitempo.svg "$(s 44)" "$(s 44)" "$(s 44)" "$win/Square44x44Logo.scale-$scale.png"
  placed unitempo.svg "$(s 100)" "$(s 150)" "$(s 150)" "$win/Square150x150Logo.scale-$scale.png"
  placed unitempo.svg "$(s 100)" "$(s 310)" "$(s 150)" "$win/Wide310x150Logo.scale-$scale.png"
  placed unitempo.svg "$(s 50)" "$(s 50)" "$(s 50)" "$win/StoreLogo.scale-$scale.png"
  square unitempo-ics.svg "$(s 64)" "$win/ics.scale-$scale.png"
done
for size in 16 24 32 48 256; do
  drawing=unitempo.svg
  [ "$size" -gt 24 ] || drawing=unitempo-small.svg
  for form in "" _altform-unplated _altform-lightunplated; do
    desktop "$drawing" "$size" "$win/Square44x44Logo.targetsize-$size$form.png"
  done
done
