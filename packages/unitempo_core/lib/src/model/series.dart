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
    weekStart: switch (parts['WKST']) {
      final d? when _byDay.contains(d) => _byDay.indexOf(d) + 1,
      _ => DateTime.monday,
    },
  );
}

UtcRecurrence? utcRule({
  required RecurrenceFrequency frequency,
  int interval = 1,
  Set<int> weekdays = const {},
  int? count,
  DateTime? untilUtc,
  required DateTime firstStartUtc,
  String? zone,
  DateTime? nextStartUtc,
  int weekStart = DateTime.monday,
}) {
  final at = zone == null || nextStartUtc == null
      ? firstStartUtc
      : _atSeriesTime(nextStartUtc, firstStartUtc, zone);
  final shift = zone == null ? 0 : dayOffset(at, zone);
  final localWeekdays = weekdays.isNotEmpty
      ? weekdays
      : {_weekday(at.weekday + shift)};
  if (frequency == RecurrenceFrequency.weekly &&
      !localWeekdays.contains(
        zone == null
            ? firstStartUtc.weekday
            : _weekday(firstStartUtc.weekday + dayOffset(firstStartUtc, zone)),
      )) {
    return null;
  }
  if (frequency == RecurrenceFrequency.weekly &&
      interval > 1 &&
      !_sameWeeks(localWeekdays, shift, weekStart)) {
    return null;
  }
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
    ?_nearest(old, rule, newStartUtc, newStartUtc.difference(oldStartUtc)),
];

DateTime? _nearest(
  DateTime old,
  UtcRecurrence? rule,
  DateTime start,
  Duration shift,
) {
  if (rule == null) return old.add(shift);
  const reach = Duration(hours: 12);
  DateTime? nearest;
  for (final o in rule.occurrences(start)) {
    if (o.isAfter(old.add(reach))) break;
    final distance = o.difference(old).abs();
    if (distance <= reach &&
        (nearest == null || distance < nearest.difference(old).abs())) {
      nearest = o;
    }
  }
  return nearest;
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
  if (zone == null) return wall;
  final instant = value.endsWith('Z') ? wall : utcFromWallClock(wall, zone);
  final local = localTime(instant, zone);
  return endOfDay(DateTime.utc(local.year, local.month, local.day), zone);
}

DateTime _atSeriesTime(DateTime day, DateTime firstStartUtc, String zone) {
  final date = localTime(day, zone);
  final time = localTime(firstStartUtc, zone);
  return utcFromWallClock(
    DateTime.utc(date.year, date.month, date.day, time.hour, time.minute),
    zone,
  );
}

bool _sameWeeks(Set<int> localWeekdays, int shift, int weekStart) =>
    {
      for (final d in localWeekdays)
        (d - shift - DateTime.monday) % 7 - (d - weekStart) % 7,
    }.length <=
    1;

int _weekday(int d) => (d - 1) % 7 + 1;

const _writableParts = {'FREQ', 'INTERVAL', 'BYDAY', 'COUNT', 'UNTIL', 'WKST'};
const _byDay = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
