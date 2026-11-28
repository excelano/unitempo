// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:math';

/// The Sun's altitude at sunrise and sunset, in degrees: its center, with
/// refraction.
const _horizon = -0.833;

/// One solar day at a place: its noon, and its sunrise and sunset unless the
/// Sun stays above or below the horizon all day.
final class SunDay {
  const SunDay({
    required this.noon,
    this.sunrise,
    this.sunset,
    this.polarDay = false,
  });

  final DateTime noon;
  final DateTime? sunrise, sunset;

  /// Whether the Sun stays above the horizon all day; with no sunrise and
  /// this false, it stays below.
  final bool polarDay;
}

/// The solar day [date] names at [latitude] and [longitude] (degrees, north
/// and east positive), by NOAA's general solar position calculation.
/// [date] is a UTC midnight; every instant returned is UTC.
SunDay sunDay(DateTime date, double latitude, double longitude) {
  final midnight = DateTime.utc(date.year, date.month, date.day);
  final noon = _noon(midnight, longitude);
  final hoursSinceMidnight =
      noon.difference(midnight).inMicroseconds / Duration.microsecondsPerHour;
  final (_, declination) = _terms(midnight, hoursSinceMidnight);
  final phi = latitude * pi / 180;
  final x =
      (sin(_horizon * pi / 180) - sin(phi) * sin(declination)) /
      (cos(phi) * cos(declination));
  if (x < -1) return SunDay(noon: noon, polarDay: true);
  if (x > 1) return SunDay(noon: noon);
  final half = _seconds(acos(x) * 180 / pi * 240);
  return SunDay(
    noon: noon,
    sunrise: noon.subtract(half),
    sunset: noon.add(half),
  );
}

/// The daylight within [from, to), sorted: from each sunrise to its sunset,
/// and over a polar day from the solar midnight before it to the one after,
/// or where a neighbor sets or rises, from that instant mirrored about the
/// solar midnight between them, so that the night centers on it.
List<({DateTime start, DateTime end})> daylightBetween(
  double latitude,
  double longitude,
  DateTime from,
  DateTime to,
) {
  final days = _daysAround(latitude, longitude, from, to);
  final bands = <({DateTime start, DateTime end})>[];
  for (var i = 1; i < days.length - 1; i++) {
    final day = days[i];
    final (start, end) = day.polarDay
        ? (
            _mirror(days[i - 1].sunset, _between(days[i - 1].noon, day.noon)),
            _mirror(days[i + 1].sunrise, _between(day.noon, days[i + 1].noon)),
          )
        : (day.sunrise, day.sunset);
    if (start == null || end == null) continue;
    final clipped = (
      start: start.isBefore(from) ? from : start,
      end: end.isAfter(to) ? to : end,
    );
    if (!clipped.start.isBefore(clipped.end)) continue;
    if (bands.isNotEmpty && !clipped.start.isAfter(bands.last.end)) {
      bands.last = (start: bands.last.start, end: clipped.end);
    } else {
      bands.add(clipped);
    }
  }
  return bands;
}

/// The solar noons within [from, to).
List<DateTime> solarNoonsBetween(
  double latitude,
  double longitude,
  DateTime from,
  DateTime to,
) => [
  for (final day in _daysAround(latitude, longitude, from, to))
    if (!day.noon.isBefore(from) && day.noon.isBefore(to)) day.noon,
];

/// The solar days of every UTC date from two before [from] to two after
/// [to], so that each one touching the range has a neighbor on both sides.
List<SunDay> _daysAround(
  double latitude,
  double longitude,
  DateTime from,
  DateTime to,
) {
  final first = DateTime.utc(from.year, from.month, from.day - 2);
  final last = DateTime.utc(to.year, to.month, to.day + 2);
  return [
    for (
      var d = first;
      !d.isAfter(last);
      d = DateTime.utc(d.year, d.month, d.day + 1)
    )
      sunDay(d, latitude, longitude),
  ];
}

DateTime _between(DateTime a, DateTime b) =>
    a.add(Duration(microseconds: b.difference(a).inMicroseconds ~/ 2));

DateTime _mirror(DateTime? instant, DateTime midnight) =>
    instant == null ? midnight : midnight.add(midnight.difference(instant));

DateTime _noon(DateTime midnight, double longitude) {
  final (equationOfTime, _) = _terms(midnight, 12 - longitude / 15);
  return midnight.add(_seconds((720 - 4 * longitude - equationOfTime) * 60));
}

/// The equation of time in minutes and the declination in radians, at
/// [hour] hours from [midnight], which falls below 0 or above 24 when the
/// instant is on another UTC date.
(double, double) _terms(DateTime midnight, double hour) {
  final year = midnight.year;
  final leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
  final dayOfYear = midnight.difference(DateTime.utc(year)).inDays + 1;
  final g = 2 * pi / (leap ? 366 : 365) * (dayOfYear - 1 + (hour - 12) / 24);
  final equationOfTime =
      229.18 *
      (0.000075 +
          0.001868 * cos(g) -
          0.032077 * sin(g) -
          0.014615 * cos(2 * g) -
          0.040849 * sin(2 * g));
  final declination =
      0.006918 -
      0.399912 * cos(g) +
      0.070257 * sin(g) -
      0.006758 * cos(2 * g) +
      0.000907 * sin(2 * g) -
      0.002697 * cos(3 * g) +
      0.00148 * sin(3 * g);
  return (equationOfTime, declination);
}

Duration _seconds(double seconds) =>
    Duration(microseconds: (seconds * 1e6).round());
