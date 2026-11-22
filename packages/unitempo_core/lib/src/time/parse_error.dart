// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'time_locale.dart';

sealed class TimeParseException implements Exception {
  const TimeParseException(this.input, this.locale);

  final String input;
  final TimeLocale locale;

  String get message;

  @override
  String toString() => message;
}

final class UnreadableTime extends TimeParseException {
  const UnreadableTime(super.input, super.locale);

  @override
  String get message => switch (locale) {
    TimeLocale.en => 'Can\'t read "$input" as a date and time',
    TimeLocale.de => '„$input“ ist keine lesbare Angabe von Datum und Uhrzeit',
  };
}

final class MissingOffset extends TimeParseException {
  const MissingOffset(super.input, super.locale);

  @override
  String get message => switch (locale) {
    TimeLocale.en => '"$input" has no UTC offset, so it names no instant',
    TimeLocale.de =>
      '„$input“ hat keinen UTC-Versatz und nennt daher keinen Zeitpunkt',
  };
}

final class MissingTime extends TimeParseException {
  const MissingTime(super.input, super.locale);

  @override
  String get message => switch (locale) {
    TimeLocale.en => '"$input" has no time of day',
    TimeLocale.de => '„$input“ enthält keine Uhrzeit',
  };
}

final class NoSuchDate extends TimeParseException {
  const NoSuchDate(
    super.input,
    super.locale, {
    required this.month,
    required this.day,
    this.year,
  });

  final int month;
  final int day;
  final int? year;

  @override
  String get message {
    final date = _spokenDate(locale, month, day, year);
    return switch (locale) {
      TimeLocale.en => '$date does not exist',
      TimeLocale.de => 'Den $date gibt es nicht',
    };
  }
}

final class WeekdayMismatch extends TimeParseException {
  const WeekdayMismatch(super.input, super.locale, {required this.date});

  /// The date as given, at 00:00 UTC; its weekday is the actual one.
  final DateTime date;

  @override
  String get message {
    final spoken = _spokenDate(locale, date.month, date.day, date.year);
    final weekday = locale.weekday(date.weekday);
    return switch (locale) {
      TimeLocale.en => '$spoken is a $weekday',
      TimeLocale.de => 'Der $spoken ist ein $weekday',
    };
  }
}

String _spokenDate(TimeLocale locale, int month, int day, int? year) {
  final name = locale.month(month);
  return switch ((locale, year)) {
    (TimeLocale.en, null) => '$name $day',
    (TimeLocale.en, _) => '$name $day, $year',
    (TimeLocale.de, null) => '$day. $name',
    (TimeLocale.de, _) => '$day. $name $year',
  };
}
