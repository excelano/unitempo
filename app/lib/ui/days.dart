// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:unitempo_core/unitempo_core.dart';

/// 00:00 UTC on the UTC day of [instant].
DateTime utcDay(DateTime instant) {
  final t = instant.toUtc();
  return DateTime.utc(t.year, t.month, t.day);
}

/// The first day of [day]'s week, the week starting on [firstWeekday]
/// ([DateTime.monday] to [DateTime.sunday]).
DateTime weekStartOf(DateTime day, int firstWeekday) =>
    utcDay(day).subtract(Duration(days: (day.weekday - firstWeekday) % 7));

/// The Monday of [day]'s ISO week.
DateTime mondayOf(DateTime day) =>
    utcDay(day).subtract(Duration(days: day.weekday - 1));

DateTime addDays(DateTime day, int days) => day.add(Duration(days: days));

DateTime firstOfMonth(DateTime day, [int monthsLater = 0]) =>
    DateTime.utc(day.year, day.month + monthsLater);

/// Where the views' days begin: at 00:00 UTC, or at midnight in [zone].
/// A day is named by its date, `DateTime.utc(year, month, day)`.
final class DayFrame {
  const DayFrame.utc() : zone = null;
  const DayFrame.local(String this.zone);

  final String? zone;

  /// The instant [date] begins.
  DateTime start(DateTime date) => switch (zone) {
    final zone? => localDayStart(date, zone),
    null => utcDay(date),
  };

  /// The instant the day after [date] begins.
  DateTime end(DateTime date) => start(addDays(date, 1));

  /// The date [instant] falls on.
  DateTime dayOf(DateTime instant) => switch (zone) {
    final zone? => () {
      final local = localTime(instant, zone);
      return DateTime.utc(local.year, local.month, local.day);
    }(),
    null => utcDay(instant),
  };

  /// The length of [date] in minutes: 1,440, or 1,380 or 1,500 on a day the
  /// zone's clocks change.
  int minutes(DateTime date) => end(date).difference(start(date)).inMinutes;
}
