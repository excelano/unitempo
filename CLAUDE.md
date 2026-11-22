# CLAUDE.md

Unitempo is a Flutter calendar over the user's own Google, Microsoft or iCloud calendar, shown and scheduled in UTC. The spec is `SPEC.md` in the repo root, gitignored; read it before starting a milestone.

## Layout

The root `pubspec.yaml` is a pub workspace, with one `pubspec.lock` for every member.

- `packages/unitempo_core/` is pure Dart with no Flutter dependency: the time core in `lib/src/time/`, and later the provider clients, auth and domain model. Its public API is exported from `lib/unitempo_core.dart`.

## Toolchain

Flutter stable lives in `~/.local/share/flutter`, with `flutter` and `dart` linked into `~/.local/bin`.

## Commands

Run from the repo root unless noted.

| Task | Command |
|---|---|
| Fetch dependencies | `dart pub get` |
| Test the core | `cd packages/unitempo_core && dart test` |
| One test file | `cd packages/unitempo_core && dart test test/time/format_test.dart` |
| Analyze | `dart analyze packages/unitempo_core` |
| Format | `dart format packages` |

## Rules for the time core

Every instant the core returns is a UTC `DateTime`, and every day it reasons about is a UTC day. A time zone appears only as a parameter to a display helper and is never stored. Formatters and parsers take a `TimeLocale` (`en` by default, `de`); month and weekday names live in `TimeLocale`, not in `intl`. The §4.5 vectors in the spec are tests and must stay green.

Tests are written before the code they cover.
