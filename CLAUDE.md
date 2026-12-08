# CLAUDE.md

Unitempo is a Flutter calendar over the user's own Google, Microsoft or iCloud calendar, shown and scheduled in UTC. The spec is `SPEC.md` in the repo root, gitignored; read it before starting a milestone.

## Layout

The root `pubspec.yaml` is a pub workspace, with one `pubspec.lock` for every member.

- `packages/unitempo_core/` is pure Dart with no Flutter dependency: the time core in `lib/src/time/`, the domain model and the `CalendarProvider` interface in `lib/src/model/`, OAuth with PKCE and a loopback redirect in `lib/src/auth/`, an iCalendar reader and writer in `lib/src/ical/`, and one provider per service in `lib/src/providers/` (Google Calendar API, Microsoft Graph, iCloud over CalDAV). Its public API is exported from `lib/unitempo_core.dart`.
- `app/` is the Flutter app, identifier `com.excelano.unitempo`. `lib/state/` holds the settings and the `CalendarStore` over every connected provider, `lib/sample/` an in-memory provider with sample events, and `lib/ui/` the screens. The icon is drawn in `packaging/icon/` and every platform's icon file is rendered from those SVGs, never edited by hand. The display name is the `appName` constant in `lib/app.dart`; the Linux window title in `linux/runner/my_application.cc` repeats it.

## Platforms

Unitempo ships on Linux and Windows, and Android and iOS (iPhone and iPad) follow on the same codebase, so every feature works by touch at phone width as well as with a mouse and keyboard: a keyboard shortcut repeats something on screen, a mouse gesture has a touch equivalent, and nothing new depends on the loopback redirect or on a desktop-only API without a path for the phones.

## Toolchain

Flutter stable lives in `~/.local/share/flutter`, with `flutter` and `dart` linked into `~/.local/bin`. Material widgets come from the `material_ui` package and its localization delegates; `package:flutter/material.dart` and the Material and Cupertino delegates in `flutter_localizations` are deprecated in this Flutter and must not be used.

## Commands

Run from the repo root unless noted.

| Task | Command |
|---|---|
| Fetch dependencies | `flutter pub get` |
| Test the core | `cd packages/unitempo_core && dart test` |
| Test the app | `cd app && flutter test` |
| Analyze | `dart analyze packages/unitempo_core && (cd app && flutter analyze)` |
| Format | `dart format packages app/lib app/test` |
| Run on Linux | `cd app && flutter run -d linux --dart-define-from-file=google_oauth.json` |
| Build for Linux | `cd app && flutter build linux --dart-define-from-file=google_oauth.json` |
| Build for the iOS simulator (on macmini, which has Flutter in `~/.local/share/flutter`) | `cd app && flutter build ios --simulator --debug --dart-define-from-file=google_oauth.json`, then `xcrun simctl install booted build/ios/iphonesimulator/Runner.app` |
| Render the icons | `packaging/icon/render.sh` (needs `rsvg-convert` and `magick`) |
| Build the Debian package | `packaging/debian/build-deb.sh` (builds the Linux release, writes `dist/unitempo_<version>_<arch>.deb`) |
| Build the MSIX (on Windows) | `packaging\windows\build-msix.ps1` with `STORE_PUBLISHER` set (builds the Windows release, writes `dist\Unitempo-<version>.0-x64.msix`; `-SelfSign` to install it locally) |

Releases go through `build-release` and `ship-apt` with the repo's kind `flutter`; the version is the one in `app/pubspec.yaml`, and `packaging/debian/changelog` gets each release's entry.

`app/google_oauth.json` is gitignored and holds `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` from the Desktop OAuth client in Google Cloud project `unitempo` (the registration is recorded in `packaging/google-oauth.toml`). It is built from the client JSON the console downloads, keeping only those two values. Google treats an installed app's client secret as non-confidential, since it ships inside every binary; it stays out of the repo so GitHub secret scanning has nothing to flag. `build-release` copies it into the `UNITEMPO_FILES` Actions secret of `excelano/build` before each Windows build, so this file is the copy of record.

To see the app without opening a window on the desktop, run the built bundle under `xvfb-run` with `GDK_BACKEND=x11` and `WAYLAND_DISPLAY` unset, drive it with `xdotool` and capture it with `import -window root`. Setting `LANGUAGE=de` shows it in German. The Linux app is single-instance, so a second start hands its files to the running window; `UNITEMPO_NON_UNIQUE=1` runs a separate copy beside one already open.

## Localization

Every user-facing string in the app goes through `gen_l10n`: `app/lib/l10n/app_en.arb` is the template and `app_de.arb` carries every key. The generated `app_localizations*.dart` files are rebuilt by `flutter pub get` and every build, and are gitignored. Text that leaves the device in the invitation language (the line to say, the courtesy line) is built by the core in a `TimeLocale`, not taken from the ARB files, because the invitation language can differ from the app language.

## Rules for the time core

Every instant the core returns is a UTC `DateTime`, and every day it reasons about is a UTC day. The app's views divide days by the `localDays` setting through `DayFrame` (`app/lib/ui/days.dart`): a day is named by its date, and the frame gives the instant it starts, at local midnight in the device zone or at 00:00 UTC. A time zone appears only as a parameter to a display helper and is never stored. Formatters and parsers take a `TimeLocale` (`en` by default, `de`); month and weekday names live in `TimeLocale`, not in `intl`. The §4.5 vectors in the spec are tests and must stay green.

Tests are written before the code they cover.
