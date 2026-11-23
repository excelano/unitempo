// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// The wall clock in an IANA zone at a UTC instant, for display only.
final class LocalTime {
  const LocalTime({
    required this.year,
    required this.month,
    required this.day,
    required this.hour,
    required this.minute,
    required this.offset,
    required this.dayOffset,
  });

  final int year, month, day, hour, minute;

  /// The zone's UTC offset at that instant.
  final Duration offset;

  /// The local date minus the UTC date, in days: −1, 0 or +1.
  final int dayOffset;

  int get weekday => DateTime.utc(year, month, day).weekday;
}

final class OffsetChange {
  const OffsetChange(this.atUtc, this.before, this.after);

  final DateTime atUtc;
  final Duration before, after;
}

LocalTime localTime(DateTime instant, String zone) {
  final utc = instant.toUtc();
  final offset = _location(
    zone,
  ).lookupTimeZone(utc.millisecondsSinceEpoch).timeZone.offset;
  final wall = utc.add(offset);
  final localDate = DateTime.utc(wall.year, wall.month, wall.day);
  final utcDate = DateTime.utc(utc.year, utc.month, utc.day);
  return LocalTime(
    year: wall.year,
    month: wall.month,
    day: wall.day,
    hour: wall.hour,
    minute: wall.minute,
    offset: offset,
    dayOffset: localDate.difference(utcDate).inDays,
  );
}

int dayOffset(DateTime instant, String zone) =>
    localTime(instant, zone).dayOffset;

/// The instants in [fromUtc, toUtc) where [zone]'s UTC offset changes.
List<OffsetChange> offsetChanges(
  String zone,
  DateTime fromUtc,
  DateTime toUtc,
) {
  final location = _location(zone);
  final from = fromUtc.millisecondsSinceEpoch;
  final to = toUtc.millisecondsSinceEpoch;
  return [
    for (var i = 0; i < location.transitionAt.length; i++)
      if (location.transitionAt[i] case final at when at >= from && at < to)
        ?_change(location, at, location.zones[location.transitionZone[i]]),
  ];
}

OffsetChange? _change(tz.Location location, int at, tz.TimeZone next) {
  final before = location.lookupTimeZone(at - 1).timeZone.offset;
  if (before == next.offset) return null;
  return OffsetChange(
    DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
    before,
    next.offset,
  );
}

/// `CST, UTC−6`: the abbreviation the zone uses at [instant], when it has
/// one of letters, and its offset from UTC then.
String zoneAbbreviation(String zone, DateTime instant) {
  final tz = _location(
    zone,
  ).lookupTimeZone(instant.toUtc().millisecondsSinceEpoch).timeZone;
  final minutes = tz.offset.inMinutes;
  final offset = minutes == 0
      ? 'UTC'
      : 'UTC${minutes < 0 ? '−' : '+'}${minutes.abs() ~/ 60}'
            '${minutes.abs() % 60 == 0 ? '' : ':${(minutes.abs() % 60).toString().padLeft(2, '0')}'}';
  final name = tz.abbreviation;
  return RegExp(r'^[A-Za-z]+$').hasMatch(name) && name != 'UTC'
      ? '$name, $offset'
      : offset;
}

/// The place shown for a zone: the last part of its name, `Buenos Aires`,
/// or a chosen city where the zone's own is not the one people know it by.
String zoneCity(String zone) =>
    _shownCities[zone] ?? zone.split('/').last.replaceAll('_', ' ');

const _shownCities = {'America/Chicago': 'Houston'};

/// Zones whose name or shown city contains [query], ignoring case.
List<String> zonesMatching(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  return [
    for (final zone in ianaZones())
      if (zone.toLowerCase().replaceAll('_', ' ').contains(q) ||
          zoneCity(zone).toLowerCase().contains(q))
        zone,
  ];
}

/// Every IANA zone name, sorted.
/// The UTC instant at which the wall clock in [zone] reads [wallClock]'s
/// date and time; [wallClock]'s own zone is ignored.
DateTime utcFromWallClock(DateTime wallClock, String zone) =>
    DateTime.fromMillisecondsSinceEpoch(
      tz.TZDateTime(
        _location(zone),
        wallClock.year,
        wallClock.month,
        wallClock.day,
        wallClock.hour,
        wallClock.minute,
        wallClock.second,
      ).millisecondsSinceEpoch,
      isUtc: true,
    );

List<String> ianaZones() {
  _loadDatabase();
  return tz.timeZoneDatabase.locations.keys.toList()..sort();
}

var _databaseLoaded = false;

void _loadDatabase() {
  if (_databaseLoaded) return;
  tzdata.initializeTimeZones();
  _databaseLoaded = true;
}

tz.Location _location(String zone) {
  _loadDatabase();
  try {
    return tz.getLocation(zone);
  } on tz.LocationNotFoundException {
    throw ArgumentError.value(zone, 'zone', 'not an IANA time zone');
  }
}
