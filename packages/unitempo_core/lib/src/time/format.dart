// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'time_locale.dart';
import 'zone.dart';

/// `Friday, March 13 · 15:00 UTC`: the line to say.
String formatLong(DateTime instant, {TimeLocale locale = TimeLocale.en}) =>
    '${formatLongDate(instant, locale: locale)} · ${formatClock(instant)} UTC';

/// `Friday, March 13 · 15:00 UTC (10:00 Chicago, 16:00 Berlin)`: the line
/// to say with the local time in each of [zones], named by its city. A zone
/// whose date differs from the UTC date gives its weekday: `Sat 02:00`.
String formatLongWithZones(
  DateTime instant,
  Iterable<String> zones, {
  TimeLocale locale = TimeLocale.en,
}) {
  final line = formatLong(instant, locale: locale);
  if (zones.isEmpty) return line;
  final times = [
    for (final zone in zones.toSet())
      switch (localTime(instant, zone)) {
        final local when local.dayOffset == 0 =>
          '${_two(local.hour)}:${_two(local.minute)} ${zoneCity(zone)}',
        final local =>
          '${formatLocal(local, locale: locale)} ${zoneCity(zone)}',
      },
  ];
  return '$line (${times.join(', ')})';
}

/// `Friday, March 13`, or with [year] `Friday, March 13, 2026`
String formatLongDate(
  DateTime instant, {
  TimeLocale locale = TimeLocale.en,
  bool year = false,
}) {
  final t = instant.toUtc();
  final weekday = locale.weekday(t.weekday);
  final month = locale.month(t.month);
  return switch ((locale, year)) {
    (TimeLocale.en, false) => '$weekday, $month ${t.day}',
    (TimeLocale.en, true) => '$weekday, $month ${t.day}, ${t.year}',
    (TimeLocale.de, false) => '$weekday, ${t.day}. $month',
    (TimeLocale.de, true) => '$weekday, ${t.day}. $month ${t.year}',
  };
}

/// `Fri 13 Mar 15:00Z`
String formatCompact(DateTime instant, {TimeLocale locale = TimeLocale.en}) =>
    '${_shortDate(instant.toUtc(), locale)} ${formatClock(instant)}Z';

/// `Fri 13 Mar 2026`
String formatDate(DateTime instant, {TimeLocale locale = TimeLocale.en}) {
  final t = instant.toUtc();
  return '${_shortDate(t, locale)} ${t.year}';
}

/// `2026-03-13T15:00Z`, with seconds only when there are some.
String formatIso(DateTime instant) {
  final t = instant.toUtc();
  final date =
      '${t.year.toString().padLeft(4, '0')}-${_two(t.month)}-${_two(t.day)}';
  final seconds = t.second == 0 ? '' : ':${_two(t.second)}';
  return '${date}T${formatClock(t)}${seconds}Z';
}

/// `15:00`, the UTC time of day.
String formatClock(DateTime instant) {
  final t = instant.toUtc();
  return '${_two(t.hour)}:${_two(t.minute)}';
}

/// `Thu 19:00`, a wall clock in some zone.
String formatLocal(LocalTime local, {TimeLocale locale = TimeLocale.en}) =>
    '${locale.shortWeekday(local.weekday)} ${_two(local.hour)}:${_two(local.minute)}';

/// `+1d`, `−1d`, or nothing on the same date.
String formatDayOffset(int days) => switch (days) {
  0 => '',
  > 0 => '+${days}d',
  _ => '−${-days}d',
};

/// The line Unitempo adds to an invitation's description.
String courtesyLine(DateTime start, {TimeLocale locale = TimeLocale.en}) =>
    _courtesyTemplate(locale)
        .replaceFirst('{clock}', formatClock(start))
        .replaceFirst('{date}', formatLongDate(start, locale: locale));

/// Whether [text] is a [courtesyLine], for any time and any locale.
bool isCourtesyLine(String text) =>
    _courtesyPatterns.any((pattern) => pattern.hasMatch(text.trim()));

String _courtesyTemplate(TimeLocale locale) => switch (locale) {
  TimeLocale.en =>
    'Scheduled for {clock} UTC on {date}. '
        'Your calendar shows this in your local time.',
  TimeLocale.de =>
    'Geplant für {clock} UTC am {date}. '
        'Ihr Kalender zeigt den Termin in Ihrer Ortszeit an.',
};

final _courtesyPatterns = [
  for (final locale in TimeLocale.values)
    RegExp(
      '^${_courtesyTemplate(locale).split(RegExp(r'\{\w+\}')).map(RegExp.escape).join('.+')}\$',
    ),
];

String _shortDate(DateTime t, TimeLocale locale) {
  final weekday = locale.shortWeekday(t.weekday);
  final month = locale.shortMonth(t.month);
  return switch (locale) {
    TimeLocale.en => '$weekday ${t.day} $month',
    TimeLocale.de => '$weekday ${t.day}. $month',
  };
}

String _two(int n) => n.toString().padLeft(2, '0');
