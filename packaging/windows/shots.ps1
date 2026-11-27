# The Microsoft Store screenshots of Unitempo, as recipes.
#
# `take-shots.ps1` beside this takes a set given the recipes for it, and
# `screenshot.ps1` under that is the driver; both are the same in every
# repository with a window to photograph. This file is Unitempo's part: which
# build, which frames, and what happens in the window before each shutter.
# `shots-winstore` runs it once per listing language, and running it by hand
# on the Windows machine is the same command:
#
#     powershell -ExecutionPolicy Bypass -File packaging\windows\shots.ps1 -Lang de
#
# WHAT THE SET SHOWS
#
# The sample calendar, which Unitempo shows while no account is connected, so
# the frames hold no one's real meetings. Its events are placed relative to
# the day the set is taken, so no recipe clicks an event: every action below
# presses a control that stays where it is whatever the date.
#
# The coordinates are measured from the frame's top-left corner at the size
# declared here, off a reference frame of each language, since German labels
# are wider than English ones. Retake the reference when the window changes:
#
#     powershell -ExecutionPolicy Bypass -File packaging\windows\shots.ps1 -Reference -Lang en
#
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

[CmdletBinding()]
param(
    [switch] $Reference,
    [string] $OutDir,
    [ValidateSet('en', 'de')]
    [string] $Lang = 'en'
)

$ErrorActionPreference = 'Stop'

. "$PSScriptRoot\take-shots.ps1"

$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

# --- the configuration ------------------------------------------------------

$WIDTH = 1366
$HEIGHT = 768

# The release build shots-winstore makes before it runs this.
$EXE = Join-Path $root 'app\build\windows\x64\runner\Release\unitempo.exe'
$PROCESS = 'unitempo'

if (-not $OutDir) { $OutDir = Join-Path $root 'dist\screenshots' }

# Unitempo's own files on this machine. Connected accounts there would put
# real calendars in the frames, and a language chosen in Settings would win
# over the one this set is taken in, so they are moved aside for the set and
# put back after it, whatever happens in between.
$DATA = Join-Path $env:APPDATA 'Excelano\Unitempo'
$ASIDE = "$DATA.aside"

# The controls, each "X,Y" in the frame. The view switcher's segments sit at
# the same place in both languages; the New event button is narrower in
# German, so its middle moves.
$MONTH = '719,57'                                          # the Month segment of the view switcher
$AGENDA = '793,57'                                         # the Agenda segment
$NEW_EVENT = if ($Lang -eq 'de') { '1270,723' } else { '1280,723' }   # the New event button, bottom right
$FIRST_IN_AGENDA = '300,160'                               # the agenda's first meeting, whichever it is

# --- the shots --------------------------------------------------------------

function Get-Shots {
    # The week in UTC with local time beside it, the default view.
    Shot '01-week' @()

    # A new meeting: the start in UTC, the local time, the line to say and
    # the clash check.
    Shot '02-scheduling-in-utc' @("click $NEW_EVENT")

    Shot '03-month' @("click $MONTH")

    # One meeting opened from the agenda, which starts today: an invitation
    # to answer, or a meeting of the user's with its attendees' answers,
    # depending on the day the set is taken.
    Shot '04-a-meeting' @("click $AGENDA", "click $FIRST_IN_AGENDA")
}

if (Test-Path $ASIDE) {
    Refuse "$ASIDE is left from an earlier set; put it back as $DATA by hand first"
}
$moved = Test-Path $DATA
if ($moved) { Move-Item $DATA $ASIDE }
try {
    Take-Shots -Launch @('exe', $EXE) -Process $PROCESS `
        -Width $WIDTH -Height $HEIGHT -OutDir $OutDir -Lang $Lang -Reference:$Reference
} finally {
    Get-Process $PROCESS -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 1
    if (Test-Path $DATA) { Remove-Item -Recurse -Force $DATA }
    if ($moved) { Move-Item $ASIDE $DATA }
}
