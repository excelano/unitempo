# CLAUDE.md

Unitempo is a Flutter calendar over the user's own Google, Microsoft or iCloud calendar, shown and scheduled in UTC. The spec is `SPEC.md` in the repo root, gitignored; read it before starting a milestone.

## Layout

The root `pubspec.yaml` is a pub workspace, with one `pubspec.lock` for every member.

- `packages/unitempo_core/` is pure Dart with no Flutter dependency: the time core in `lib/src/time/`, and the domain model and the `CalendarProvider` interface in `lib/src/model/`. Its public API is exported from `lib/unitempo_core.dart`.
- `app/` is the Flutter app, identifier `com.excelano.unitempo`. `lib/state/` holds the settings and the `CalendarStore` over every connected provider, `lib/sample/` an in-memory provider with sample events, and `lib/ui/` the screens. The display name is the `appName` constant in `lib/app.dart`; the Linux window title in `linux/runner/my_application.cc` repeats it.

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
| Run on Linux | `cd app && flutter run -d linux` |
| Build for Linux | `cd app && flutter build linux` |

To see the app without opening a window on the desktop, run the built bundle under `xvfb-run` with `GDK_BACKEND=x11` and `WAYLAND_DISPLAY` unset, drive it with `xdotool` and capture it with `import -window root`. Setting `LANGUAGE=de` shows it in German.

## Localization

Every user-facing string in the app goes through `gen_l10n`: `app/lib/l10n/app_en.arb` is the template and `app_de.arb` carries every key. The generated `app_localizations*.dart` files are rebuilt by `flutter pub get` and every build, and are gitignored. Text that leaves the device in the invitation language (the line to say, the courtesy line) is built by the core in a `TimeLocale`, not taken from the ARB files, because the invitation language can differ from the app language.

## Rules for the time core

Every instant the core returns is a UTC `DateTime`, and every day it reasons about is a UTC day. A time zone appears only as a parameter to a display helper and is never stored. Formatters and parsers take a `TimeLocale` (`en` by default, `de`); month and weekday names live in `TimeLocale`, not in `intl`. The §4.5 vectors in the spec are tests and must stay green.

Tests are written before the code they cover.
