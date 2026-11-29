#!/usr/bin/env bash
# The App Store screenshots. shots-appstore builds the app for the simulator,
# boots it, installs the app, and calls this with the simulator, the language
# and where the frames go. app/integration_test/app_store_shots_test.dart taps
# through the sample week in the simulator's language and prints SHOT <name>
# at each screen, which this photographs.
#
#     ./packaging/ios/shots.sh --app <Runner.app> --device <udid> --lang en-us --outdir <dir>
#
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

set -euo pipefail

app= device= lang= outdir=
while [ $# -gt 0 ]; do
    case "$1" in
        --app) app=$2; shift 2 ;;
        --device) device=$2; shift 2 ;;
        --lang) lang=$2; shift 2 ;;
        --outdir) outdir=$2; shift 2 ;;
        *) echo "shots.sh: unknown argument $1" >&2; exit 2 ;;
    esac
done
[ -n "$app" ] && [ -n "$device" ] && [ -n "$lang" ] && [ -n "$outdir" ] || { echo "shots.sh: --app, --device, --lang and --outdir are all required" >&2; exit 2; }

case "$lang" in
    en|en-us|en-US) language=en locale=en_US ;;
    de|de-de|de-DE) language=de locale=de_DE ;;
    *) echo "shots.sh: no set is written for $lang" >&2; exit 2 ;;
esac

command -v flutter >/dev/null || { echo "shots.sh: no flutter on PATH" >&2; exit 1; }
mkdir -p "$outdir"
outdir=$(cd "$outdir" && pwd)
cd "$(dirname "$0")/../../app"

defaults() { xcrun simctl spawn "$device" defaults "$@"; }
before=$(defaults read -g AppleLanguages 2>/dev/null | tr -d ' \n()"' || true)
restore() {
    if [ -n "$before" ]; then
        IFS=, read -r -a langs <<<"$before"
        defaults write -g AppleLanguages -array "${langs[@]}"
    fi
    defaults delete -g AppleLocale 2>/dev/null || true
}
trap restore EXIT
defaults write -g AppleLanguages -array "$language"
defaults write -g AppleLocale "$locale"

flutter test integration_test/app_store_shots_test.dart -d "$device" 2>&1 |
    while IFS= read -r line; do
        case "$line" in
            *"SHOT "*)
                name=${line##*SHOT }
                sleep 1
                xcrun simctl io "$device" screenshot --type=png "$outdir/$name.png" >/dev/null 2>&1
                echo "$name"
                ;;
            *"Some tests failed"* | *"[E]"*) echo "$line" >&2 ;;
        esac
    done

taken=$(find "$outdir" -name '*.png' | wc -l | tr -d ' ')
[ "$taken" -eq 6 ] || { echo "shots.sh: $taken of 6 screens photographed" >&2; exit 1; }
