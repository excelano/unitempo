// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import '../time/recurrence.dart';
import '../time/zone.dart';
import 'calendar_event.dart';

final class SeriesRule {
  SeriesRule({
    required this.startUtc,
    required this.endUtc,
    required this.recurrence,
    this.zone,
    this.cancelled = const {},
    this.changed = const {},
  });

  final DateTime startUtc, endUtc;
  final UtcRecurrence? recurrence;
  final String? zone;
  final Set<DateTime> cancelled;
  final Set<DateTime> changed;

  bool get zoned => zone != null;
}

final class SeriesEdit {
  const SeriesEdit.content(this.content) : retimed = false, recurrence = null;

  const SeriesEdit.retimed(this.content, {this.recurrence}) : retimed = true;

  final EventContent content;
  final bool retimed;
  final UtcRecurrence? recurrence;
}

UtcRecurrence? writableRule(
  String rrule, {
  required DateTime firstStartUtc,
  String? zone,
  DateTime? nextStartUtc,
}) {
  final parts = <String, String>{};
  for (final part in rrule.replaceFirst(RegExp('^RRULE:'), '').split(';')) {
    final [key, value] = part.split('=');
    parts[key.toUpperCase()] = value.toUpperCase();
  }
  if (parts.keys.any((k) => !_writableParts.contains(k))) return null;
  final frequency = switch (parts['FREQ']) {
    'DAILY' => RecurrenceFrequency.daily,
    'WEEKLY' => RecurrenceFrequency.weekly,
    _ => null,
  };
  if (frequency == null) return null;
  final byDay = parts['BYDAY']?.split(',');
  if (byDay != null &&
      (frequency == RecurrenceFrequency.daily ||
          byDay.any((d) => !_byDay.contains(d)))) {
    return null;
  }
  return utcRule(
    frequency: frequency,
    interval: int.tryParse(parts['INTERVAL'] ?? '1') ?? 1,
    weekdays: {
      for (final d in byDay ?? const <String>[]) _byDay.indexOf(d) + 1,
    },
    count: switch (parts['COUNT']) {
      final c? => int.tryParse(c),
      null => null,
    },
    untilUtc: switch (parts['UNTIL']) {
      final u? => _until(u, zone),
      null => null,
    },
    firstStartUtc: firstStartUtc,
    zone: zone,
    nextStartUtc: nextStartUtc,
  );
}

UtcRecurrence utcRule({
  required RecurrenceFrequency frequency,
  int interval = 1,
  Set<int> weekdays = const {},
  int? count,
  DateTime? untilUtc,
  required DateTime firstStartUtc,
  String? zone,
  DateTime? nextStartUtc,
}) {
  final at = zone == null || nextStartUtc == null
      ? firstStartUtc
      : _atSeriesTime(nextStartUtc, firstStartUtc, zone);
  final shift = zone == null ? 0 : dayOffset(at, zone);
  final localWeekdays = weekdays.isNotEmpty
      ? weekdays
      : {_weekday(at.weekday + shift)};
  return UtcRecurrence(
    frequency: frequency,
    interval: interval,
    weekdays: frequency == RecurrenceFrequency.weekly
        ? {for (final d in localWeekdays) _weekday(d - shift)}
        : const {},
    count: count,
    untilUtc: untilUtc,
  );
}

List<DateTime> cancelledAfterRetime(
  Set<DateTime> cancelled, {
  required UtcRecurrence? rule,
  required DateTime oldStartUtc,
  required DateTime newStartUtc,
}) => [
  for (final old in cancelled.toList()..sort())
    ?_onSameDay(old, rule, newStartUtc, newStartUtc.difference(oldStartUtc)),
];

DateTime? _onSameDay(
  DateTime old,
  UtcRecurrence? rule,
  DateTime start,
  Duration shift,
) {
  if (rule == null) return old.add(shift);
  final day = DateTime.utc(old.year, old.month, old.day);
  for (final o in rule.occurrences(start)) {
    final d = DateTime.utc(o.year, o.month, o.day);
    if (d == day) return o;
    if (d.isAfter(day)) return null;
  }
  return null;
}

DateTime endOfDay(DateTime date, String? zone) {
  final next = DateTime.utc(date.year, date.month, date.day + 1);
  return (zone == null ? next : localDayStart(next, zone)).subtract(
    const Duration(seconds: 1),
  );
}

DateTime _until(String value, String? zone) {
  final date = DateTime.utc(
    int.parse(value.substring(0, 4)),
    int.parse(value.substring(4, 6)),
    int.parse(value.substring(6, 8)),
  );
  if (value.length == 8) return endOfDay(date, zone);
  final wall = DateTime.utc(
    date.year,
    date.month,
    date.day,
    int.parse(value.substring(9, 11)),
    int.parse(value.substring(11, 13)),
    int.parse(value.substring(13, 15)),
  );
  return value.endsWith('Z') || zone == null
      ? wall
      : utcFromWallClock(wall, zone);
}

DateTime _atSeriesTime(DateTime day, DateTime firstStartUtc, String zone) {
  final date = localTime(day, zone);
  final time = localTime(firstStartUtc, zone);
  return utcFromWallClock(
    DateTime.utc(date.year, date.month, date.day, time.hour, time.minute),
    zone,
  );
}

int _weekday(int d) => (d - 1) % 7 + 1;

const _writableParts = {'FREQ', 'INTERVAL', 'BYDAY', 'COUNT', 'UNTIL', 'WKST'};
const _byDay = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
