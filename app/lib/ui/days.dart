// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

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
