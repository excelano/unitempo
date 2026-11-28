#!/usr/bin/env bash
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

set -euo pipefail

UPLOAD_KEYSTORE="$HOME/.config/ship/android-upload.jks"
UPLOAD_PASSWORD="$HOME/.config/ship/android-upload-password"

refuse() { echo "build.sh: $1" >&2; exit 1; }

kind="${1:-}"
case "$kind" in
    apk | aab) ;;
    *) refuse "usage: build.sh apk|aab  (apk: a debug-signed profile build for the emulator; aab: upload-signed for Google Play)" ;;
esac

[ -n "${ANDROID_HOME:-}" ] || refuse "ANDROID_HOME is not set"
if [ "$kind" = aab ]; then
    command -v jarsigner >/dev/null || refuse "no jarsigner; it comes with a JDK (openjdk-21-jdk-headless)"
    [ -f "$UPLOAD_KEYSTORE" ] || refuse "no upload keystore at $UPLOAD_KEYSTORE"
fi

app=$(CDPATH= cd -- "$(dirname -- "$0")/../app" && pwd)
version=$(sed -n 's/^version:[[:space:]]*\([0-9.]*\).*/\1/p' "$app/pubspec.yaml")
out="$app/build/android"
mkdir -p "$out"

cd "$app"
if [ "$kind" = apk ]; then
    flutter build apk --profile >&2
    cp build/app/outputs/flutter-apk/app-profile.apk "$out/unitempo-$version.apk"
    echo "$out/unitempo-$version.apk"
else
    flutter build appbundle --release >&2
    cp build/app/outputs/bundle/release/app-release.aab "$out/unitempo-$version.aab"
    jarsigner -keystore "$UPLOAD_KEYSTORE" -storepass:file "$UPLOAD_PASSWORD" \
        "$out/unitempo-$version.aab" upload >/dev/null
    echo "$out/unitempo-$version.aab"
fi
