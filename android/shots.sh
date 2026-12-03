#!/usr/bin/env bash
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

set -euo pipefail

package=com.excelano.unitempo

: "${ADB:?shots.sh: ADB is not set; shots-play sets it}"
: "${SHOTS_OUT:?shots.sh: SHOTS_OUT is not set; shots-play sets it}"
: "${SHOTS_LANG:?shots.sh: SHOTS_LANG is not set; shots-play sets it}"

adb() { $ADB "$@"; }
tap() { adb shell input tap "$1" "$2"; }
shoot() {
    sleep "$2"
    adb exec-out screencap -p >"$SHOTS_OUT/$1.png"
}

view_week=445
view_month=634
view_agenda=825
views_y=342
case "$SHOTS_LANG" in
    de*) wednesday_x=604 ;;
    *) wednesday_x=702 ;;
esac
day_header_y=480

adb shell pm clear "$package" >/dev/null
adb shell cmd locale set-app-locales "$package" --locales "$SHOTS_LANG"
adb shell monkey -p "$package" 1 >/dev/null 2>&1
sleep 8

tap "$view_week" "$views_y"
shoot 1-week 2

tap "$wednesday_x" "$day_header_y"
shoot 2-day 2

tap "$view_agenda" "$views_y"
shoot 3-agenda 2

tap 500 640
shoot 4-event 2
adb shell input keyevent 4
sleep 1

tap "$view_month" "$views_y"
shoot 5-month 2

tap 860 2245
sleep 2
adb shell input swipe 540 1800 540 700 300
shoot 6-editor 2
