// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'zone.dart';

enum RecurrenceFrequency { daily, weekly }

/// A series fixed in UTC: every occurrence is at the start's UTC time of day,
/// on UTC days. Weeks start on Monday.
final class UtcRecurrence {
  UtcRecurrence({
    required this.frequency,
    this.interval = 1,
    Set<int> weekdays = const {},
    this.count,
    this.untilUtc,
  }) : weekdays = Set.unmodifiable(weekdays) {
    if (interval < 1) {
      throw ArgumentError.value(interval, 'interval', 'must be at least 1');
    }
    if (count != null && count! < 1) {
      throw ArgumentError.value(count, 'count', 'must be at least 1');
    }
    if (count != null && untilUtc != null) {
      throw ArgumentError('a series ends by count or by until, not both');
    }
    switch (frequency) {
      case RecurrenceFrequency.daily when weekdays.isNotEmpty:
        throw ArgumentError.value(weekdays, 'weekdays', 'daily takes none');
      case RecurrenceFrequency.weekly when weekdays.isEmpty:
        throw ArgumentError.value(weekdays, 'weekdays', 'weekly needs some');
      case _
          when weekdays.any((d) => d < DateTime.monday || d > DateTime.sunday):
        throw ArgumentError.value(weekdays, 'weekdays', 'must be 1 to 7');
      case _:
    }
  }

  final RecurrenceFrequency frequency;

  /// Every N days or weeks.
  final int interval;

  /// UTC weekdays, [DateTime.monday] to [DateTime.sunday]; weekly only.
  final Set<int> weekdays;

  /// The number of occurrences, the first included.
  final int? count;

  /// The last instant an occurrence may start at, inclusive.
  final DateTime? untilUtc;

  /// The occurrences from [startUtc], itself the first. Unbounded when the
  /// series has neither count nor until.
  Iterable<DateTime> occurrences(DateTime startUtc) {
    final start = startUtc.toUtc();
    if (frequency == RecurrenceFrequency.weekly &&
        !weekdays.contains(start.weekday)) {
      throw ArgumentError.value(
        startUtc,
        'startUtc',
        'is not on one of the series weekdays',
      );
    }
    if (untilUtc != null && untilUtc!.isBefore(start)) {
      throw ArgumentError.value(untilUtc, 'untilUtc', 'is before the start');
    }
    var candidates = switch (frequency) {
      RecurrenceFrequency.daily => _daily(start),
      RecurrenceFrequency.weekly => _weekly(start),
    };
    if (untilUtc case final until?) {
      candidates = candidates.takeWhile((t) => !t.isAfter(until));
    }
    if (count case final n?) candidates = candidates.take(n);
    return candidates;
  }

  /// The RFC 5545 rule, to go with a DTSTART in UTC.
  String toRrule() {
    final parts = [
      'FREQ=${frequency == RecurrenceFrequency.daily ? 'DAILY' : 'WEEKLY'}',
      'INTERVAL=$interval',
      if (frequency == RecurrenceFrequency.weekly)
        'BYDAY=${(weekdays.toList()..sort()).map((d) => _byDay[d - 1]).join(',')}',
      if (count case final n?) 'COUNT=$n',
      if (untilUtc case final until?) 'UNTIL=${_basicUtc(until)}',
    ];
    return 'RRULE:${parts.join(';')}';
  }

  Iterable<DateTime> _daily(DateTime start) sync* {
    for (var k = 0; ; k += interval) {
      yield start.add(Duration(days: k));
    }
  }

  Iterable<DateTime> _weekly(DateTime start) sync* {
    final days = weekdays.toList()..sort();
    final weekStart = start.subtract(Duration(days: start.weekday - 1));
    for (var week = 0; ; week += interval) {
      for (final weekday in days) {
        final t = weekStart.add(Duration(days: week * 7 + weekday - 1));
        if (!t.isBefore(start)) yield t;
      }
    }
  }
}

/// For each occurrence whose local time in [zone] moves from the one before
/// it, the change, at that occurrence.
List<OffsetChange> seriesOffsetChanges(
  Iterable<DateTime> occurrences,
  String zone,
) {
  final changes = <OffsetChange>[];
  (DateTime, Duration)? previous;
  for (final t in occurrences) {
    final offset = localTime(t, zone).offset;
    if (previous case (final at, final before) when before != offset) {
      changes.add(
        OffsetChange(
          t,
          before,
          offset,
          beforeName: zoneAbbreviation(zone, at),
          afterName: zoneAbbreviation(zone, t),
        ),
      );
    }
    previous = (t, offset);
  }
  return changes;
}

const _byDay = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

/// `20260330T235959Z`
String _basicUtc(DateTime t) {
  final u = t.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${u.year}${two(u.month)}${two(u.day)}'
      'T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
}
