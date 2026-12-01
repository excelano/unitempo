// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'windows_zones.dart';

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
  const OffsetChange(
    this.atUtc,
    this.before,
    this.after, {
    required this.beforeName,
    required this.afterName,
  });

  final DateTime atUtc;
  final Duration before, after;

  /// The zone's abbreviations on each side of the change: `CST`, `CDT`.
  final String beforeName, afterName;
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
  final atUtc = DateTime.fromMillisecondsSinceEpoch(at, isUtc: true);
  return OffsetChange(
    atUtc,
    before,
    next.offset,
    beforeName: zoneAbbreviation(
      location.name,
      atUtc.subtract(const Duration(milliseconds: 1)),
    ),
    afterName: zoneAbbreviation(location.name, atUtc),
  );
}

/// `CST`: the abbreviation [zone] uses at [instant], or its offset where
/// the zone has no abbreviation of letters.
String zoneAbbreviation(String zone, DateTime instant) {
  final name = _zoneAt(zone, instant).abbreviation;
  return RegExp(r'^[A-Za-z]+$').hasMatch(name) && name != 'UTC'
      ? name
      : zoneOffset(zone, instant);
}

/// `UTC−6`: [zone]'s offset from UTC at [instant].
String zoneOffset(String zone, DateTime instant) {
  final minutes = _zoneAt(zone, instant).offset.inMinutes;
  if (minutes == 0) return 'UTC';
  final rest = minutes.abs() % 60;
  return 'UTC${minutes < 0 ? '−' : '+'}${minutes.abs() ~/ 60}'
      '${rest == 0 ? '' : ':${rest.toString().padLeft(2, '0')}'}';
}

tz.TimeZone _zoneAt(String zone, DateTime instant) => _location(
  zone,
).lookupTimeZone(instant.toUtc().millisecondsSinceEpoch).timeZone;

/// The city of a zone's name: `Buenos Aires`.
String zoneCity(String zone) => zone.split('/').last.replaceAll('_', ' ');

/// Zones whose name or city contains [query], ignoring case.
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

/// The first instant at which [zone]'s local date is [date]'s year, month
/// and day: local midnight, or the offset change where a zone's clocks
/// skip midnight.
DateTime localDayStart(DateTime date, String zone) =>
    utcFromWallClock(DateTime.utc(date.year, date.month, date.day), zone);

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

/// The UTC instant at which the wall clock in [zone] reads [wallClock]'s
/// date, hour and minute, or null where the zone's clocks skip that time.
/// A time the clocks pass twice is the first.
DateTime? utcFromExistingWallClock(DateTime wallClock, String zone) {
  final utc = utcFromWallClock(wallClock, zone);
  final back = localTime(utc, zone);
  return back.year == wallClock.year &&
          back.month == wallClock.month &&
          back.day == wallClock.day &&
          back.hour == wallClock.hour &&
          back.minute == wallClock.minute
      ? utc
      : null;
}

/// Every IANA zone name, sorted.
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

/// [zone] as an IANA name, or as a Windows name with or without
/// Exchange's `tzone://Microsoft/` prefix, in any case.
tz.Location _location(String zone) {
  _loadDatabase();
  final iana =
      _ianaOfWindows[zone
          .replaceFirst(RegExp('^tzone://Microsoft/', caseSensitive: false), '')
          .toLowerCase()];
  try {
    return tz.getLocation(iana ?? zone);
  } on tz.LocationNotFoundException {
    throw ArgumentError.value(zone, 'zone', 'not an IANA or Windows time zone');
  }
}

final _ianaOfWindows = {
  for (final MapEntry(:key, :value) in windowsZones.entries)
    key.toLowerCase(): value,
};
