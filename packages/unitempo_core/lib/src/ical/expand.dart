// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:rrule/rrule.dart';

import '../time/zone.dart';
import 'ical.dart';

/// One occurrence of an event: its times in UTC, the VEVENT that describes
/// it (the series, or the one that overrides this occurrence), and its
/// RECURRENCE-ID in UTC when it belongs to a series.
typedef Occurrence = ({
  DateTime startUtc,
  DateTime endUtc,
  IcalComponent event,
  DateTime? recurrenceId,
});

/// The occurrences of [calendar]'s events that overlap [fromUtc, toUtc),
/// in order. A series is expanded in the wall clock of its own zone (RFC
/// 5545 RRULE and RDATE, less EXDATE) and each occurrence converted to
/// UTC; a VEVENT with a RECURRENCE-ID replaces the occurrence it names.
List<Occurrence> expandEvents(
  IcalComponent calendar,
  DateTime fromUtc,
  DateTime toUtc,
) {
  final byUid = <String, List<IcalComponent>>{};
  for (final c in calendar.components) {
    if (c.name != 'VEVENT' || c.property('DTSTART') == null) continue;
    (byUid[c.text('UID') ?? ''] ??= []).add(c);
  }
  final found = <Occurrence>[];
  for (final events in byUid.values) {
    final master = events
        .where((e) => e.property('RECURRENCE-ID') == null)
        .firstOrNull;
    final overrides = {
      for (final e in events)
        if (e.property('RECURRENCE-ID') case final rid?)
          icalInstant(rid, calendar): e,
    };
    if (master != null) {
      found.addAll(
        _series(calendar, master, fromUtc, toUtc, overrides.keys.toSet()),
      );
    }
    for (final MapEntry(key: rid, value: e) in overrides.entries) {
      final (start, end) = _times(e, calendar);
      found.add((startUtc: start, endUtc: end, event: e, recurrenceId: rid));
    }
  }
  return [
    for (final o in found)
      if (o.startUtc.isBefore(toUtc) &&
          (o.endUtc.isAfter(fromUtc) ||
              (o.endUtc == o.startUtc && !o.startUtc.isBefore(fromUtc))))
        o,
  ]..sort((a, b) => a.startUtc.compareTo(b.startUtc));
}

Iterable<Occurrence> _series(
  IcalComponent calendar,
  IcalComponent master,
  DateTime fromUtc,
  DateTime toUtc,
  Set<DateTime> overridden,
) sync* {
  final (start, end) = _times(master, calendar);
  final length = end.difference(start);
  final rrule = master.property('RRULE');
  final rdates = [
    for (final p in master.all('RDATE')) ..._instants(p, calendar),
  ];
  if (rrule == null && rdates.isEmpty) {
    yield (startUtc: start, endUtc: end, event: master, recurrenceId: null);
    return;
  }
  final startProperty = master.property('DTSTART')!;
  final zone = isIcalDate(startProperty) || startProperty.value.endsWith('Z')
      ? null
      : startProperty.params['TZID'];
  final excluded = {
    for (final p in master.all('EXDATE')) ..._instants(p, calendar),
    ...overridden,
  };
  final instants = <DateTime>{start, ...rdates};
  if (rrule != null) {
    var rule = RecurrenceRule.fromString('RRULE:${rrule.value}');
    if (rule.until case final until?) {
      rule = rule.copyWith(until: _wall(until, zone));
    }
    final wallStart = _wall(start, zone);
    final after = _wall(
      fromUtc,
      zone,
    ).subtract(length + const Duration(days: 2));
    final before = _wall(toUtc, zone).add(const Duration(days: 2));
    if (!before.isBefore(wallStart)) {
      for (final wall in rule.getInstances(
        start: wallStart,
        after: after.isBefore(wallStart) ? wallStart : after,
        before: before,
        includeAfter: true,
      )) {
        instants.add(_utc(wall, zone));
      }
    }
  }
  for (final at in instants) {
    if (excluded.contains(at)) continue;
    yield (
      startUtc: at,
      endUtc: at.add(length),
      event: master,
      recurrenceId: at,
    );
  }
}

/// [utc] as the wall clock of [zone], marked UTC as the rrule package
/// wants; UTC itself where there is no zone.
DateTime _wall(DateTime utc, String? zone) {
  if (zone == null) return utc;
  try {
    final local = localTime(utc, zone);
    return DateTime.utc(
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute,
      utc.second,
    );
  } on ArgumentError {
    return utc;
  }
}

DateTime _utc(DateTime wall, String? zone) {
  if (zone == null) return wall;
  try {
    return utcFromWallClock(wall, zone);
  } on ArgumentError {
    return wall;
  }
}

/// Every instant an RDATE or EXDATE lists, comma-separated or not.
Iterable<DateTime> _instants(IcalProperty p, IcalComponent calendar) => [
  for (final value in p.value.split(','))
    if (value.trim().isNotEmpty)
      icalInstant(IcalProperty(p.name, p.params, value.trim()), calendar),
];

(DateTime, DateTime) _times(IcalComponent vevent, IcalComponent calendar) {
  final startProperty = vevent.property('DTSTART')!;
  final start = icalInstant(startProperty, calendar);
  if (vevent.property('DTEND') case final end?) {
    return (start, icalInstant(end, calendar));
  }
  if (vevent.text('DURATION') case final duration?) {
    return (start, start.add(icalDuration(duration)));
  }
  return (
    start,
    isIcalDate(startProperty) ? start.add(const Duration(days: 1)) : start,
  );
}
