// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'time_locale.dart';

String formatLong(DateTime instant, {TimeLocale locale = TimeLocale.en}) {
  final t = instant.toUtc();
  final weekday = locale.weekday(t.weekday);
  final month = locale.month(t.month);
  final date = switch (locale) {
    TimeLocale.en => '$weekday, $month ${t.day}',
    TimeLocale.de => '$weekday, ${t.day}. $month',
  };
  return '$date · ${_clock(t)} UTC';
}

String formatCompact(DateTime instant, {TimeLocale locale = TimeLocale.en}) {
  final t = instant.toUtc();
  final weekday = locale.shortWeekday(t.weekday);
  final month = locale.shortMonth(t.month);
  final date = switch (locale) {
    TimeLocale.en => '$weekday ${t.day} $month',
    TimeLocale.de => '$weekday ${t.day}. $month',
  };
  return '$date ${_clock(t)}Z';
}

String formatIso(DateTime instant) {
  final t = instant.toUtc();
  final date =
      '${t.year.toString().padLeft(4, '0')}-${_two(t.month)}-${_two(t.day)}';
  final seconds = t.second == 0 ? '' : ':${_two(t.second)}';
  return '${date}T${_clock(t)}${seconds}Z';
}

String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

String _two(int n) => n.toString().padLeft(2, '0');
