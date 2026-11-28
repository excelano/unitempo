// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'zone.dart';

/// The spans of [from, to) in which [zone]'s clock reads between
/// [startMinute] and [endMinute] past midnight on a Monday to Friday there,
/// in UTC. Hours that end at or before they start run past midnight and
/// belong to the day they start on.
List<({DateTime start, DateTime end})> workingHoursBetween(
  String zone,
  DateTime from,
  DateTime to, {
  required int startMinute,
  required int endMinute,
}) {
  final first = localTime(from, zone);
  final last = localTime(to, zone);
  final overnight = endMinute <= startMinute;
  final bands = <({DateTime start, DateTime end})>[];
  for (
    var date = DateTime.utc(first.year, first.month, first.day - 1);
    !date.isAfter(DateTime.utc(last.year, last.month, last.day));
    date = DateTime.utc(date.year, date.month, date.day + 1)
  ) {
    if (date.weekday > DateTime.friday) continue;
    DateTime at(int minute) => utcFromWallClock(
      DateTime.utc(date.year, date.month, date.day, 0, minute),
      zone,
    );
    final start = at(startMinute);
    final end = at(overnight ? endMinute + Duration.minutesPerDay : endMinute);
    final clippedStart = start.isBefore(from) ? from : start;
    final clippedEnd = end.isAfter(to) ? to : end;
    if (clippedStart.isBefore(clippedEnd)) {
      bands.add((start: clippedStart, end: clippedEnd));
    }
  }
  return bands;
}
