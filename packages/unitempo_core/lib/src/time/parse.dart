// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'parse_error.dart';
import 'time_locale.dart';

/// Reads [input] as a UTC instant: ISO 8601 with an explicit offset, or a
/// spoken-style date and time in English or German, read as UTC. [locale]
/// sets the language of the error message; names are accepted in either
/// language. [now] decides the year when the input gives none.
DateTime parseUtc(
  String input, {
  TimeLocale locale = TimeLocale.en,
  DateTime? now,
}) {
  final text = input.trim();
  if (_isoDate.hasMatch(text)) return _parseIso(text, input, locale);
  return _parseSpoken(text, input, locale, (now ?? DateTime.now()).toUtc());
}

final _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}');
final _iso = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:[.,](\d{1,3})\d*)?)?'
  r'(Z|[+-]\d{2}(?::?\d{2})?)?$',
  caseSensitive: false,
);

DateTime _parseIso(String text, String input, TimeLocale locale) {
  final m = _iso.firstMatch(text);
  if (m == null) throw UnreadableTime(input, locale);
  int field(int group) => int.parse(m.group(group) ?? '0');
  final (year, month, day) = (field(1), field(2), field(3));
  final (hour, minute, second) = (field(4), field(5), field(6));
  final millisecond = int.parse((m.group(7) ?? '0').padRight(3, '0'));
  final offset = m.group(8);
  if (!_isDate(year, month, day)) {
    throw NoSuchDate(input, locale, month: month, day: day, year: year);
  }
  if (hour > 23 || minute > 59 || second > 59) {
    throw UnreadableTime(input, locale);
  }
  if (offset == null) throw MissingOffset(input, locale);
  final offsetMinutes = _offsetMinutes(offset);
  if (offsetMinutes == null) throw UnreadableTime(input, locale);
  return DateTime.utc(
    year,
    month,
    day,
    hour,
    minute,
    second,
    millisecond,
  ).subtract(Duration(minutes: offsetMinutes));
}

int? _offsetMinutes(String offset) {
  if (offset.toUpperCase() == 'Z') return 0;
  final digits = offset.substring(1).replaceAll(':', '');
  final hours = int.parse(digits.substring(0, 2));
  final minutes = digits.length > 2 ? int.parse(digits.substring(2)) : 0;
  if (hours > 23 || minutes > 59) return null;
  final sign = offset.startsWith('-') ? -1 : 1;
  return sign * (hours * 60 + minutes);
}

const _fillers = {'on', 'the', 'at', 'am', 'um', 'den', 'uhr', 'utc', 'z'};
final _day = RegExp(r'^(\d{1,2})(?:\.|st|nd|rd|th)?$');
final _year = RegExp(r'^\d{4}$');
final _clock = RegExp(r'^(\d{1,2}):(\d{2})z?$');

DateTime _parseSpoken(
  String text,
  String input,
  TimeLocale locale,
  DateTime now,
) {
  final weekdays = <int>[], months = <int>[], days = <int>[], years = <int>[];
  final clocks = <(int, int)>[];
  final tokens = text
      .toLowerCase()
      .replaceAll(RegExp('[,·]'), ' ')
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty);

  for (final token in tokens) {
    if (_fillers.contains(token)) continue;
    final clock = _clock.firstMatch(token);
    final day = _day.firstMatch(token);
    if (clock != null) {
      clocks.add((int.parse(clock.group(1)!), int.parse(clock.group(2)!)));
    } else if (_year.hasMatch(token)) {
      years.add(int.parse(token));
    } else if (day != null) {
      days.add(int.parse(day.group(1)!));
    } else {
      final name = token.endsWith('.')
          ? token.substring(0, token.length - 1)
          : token;
      final weekday = _matchName(name, _weekdayNames, minLength: 2);
      final month = _matchName(name, _monthNames, minLength: 3);
      if ((weekday == null) == (month == null)) {
        throw UnreadableTime(input, locale);
      }
      if (weekday != null) weekdays.add(weekday);
      if (month != null) months.add(month);
    }
  }

  final day = days.singleOrNull;
  final month = months.singleOrNull;
  if (day == null ||
      month == null ||
      day < 1 ||
      day > 31 ||
      weekdays.length > 1 ||
      years.length > 1 ||
      clocks.length > 1) {
    throw UnreadableTime(input, locale);
  }

  final date =
      _resolveDate(month, day, years.singleOrNull, now) ??
      (throw NoSuchDate(
        input,
        locale,
        month: month,
        day: day,
        year: years.singleOrNull,
      ));
  final weekday = weekdays.singleOrNull;
  if (weekday != null && weekday != date.weekday) {
    throw WeekdayMismatch(input, locale, date: date);
  }

  final (hour, minute) =
      clocks.singleOrNull ?? (throw MissingTime(input, locale));
  if (hour > 23 || minute > 59) throw UnreadableTime(input, locale);
  return date.add(Duration(hours: hour, minutes: minute));
}

/// The date at 00:00 UTC; without [year], the first such date on or after
/// [now]'s UTC date.
DateTime? _resolveDate(int month, int day, int? year, DateTime now) {
  if (year != null) {
    return _isDate(year, month, day) ? DateTime.utc(year, month, day) : null;
  }
  final today = DateTime.utc(now.year, now.month, now.day);
  for (var y = now.year; y <= now.year + 8; y++) {
    if (!_isDate(y, month, day)) continue;
    final date = DateTime.utc(y, month, day);
    if (!date.isBefore(today)) return date;
  }
  return null;
}

bool _isDate(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1) return false;
  final date = DateTime.utc(year, month, day);
  return date.month == month && date.day == day;
}

final _weekdayNames = [
  for (final l in TimeLocale.values)
    for (var i = 1; i <= 7; i++) (i, l.weekday(i).toLowerCase()),
];
final _monthNames = [
  for (final l in TimeLocale.values)
    for (var i = 1; i <= 12; i++) (i, l.month(i).toLowerCase()),
];

/// A token matches a name when it is a prefix of it at least [minLength]
/// long, in either language, and it must match one index only.
int? _matchName(
  String token,
  List<(int, String)> names, {
  required int minLength,
}) {
  if (token.length < minLength) return null;
  final matches = {
    for (final (index, name) in names)
      if (name.startsWith(token)) index,
  };
  return matches.length == 1 ? matches.single : null;
}
