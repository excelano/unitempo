// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  final now = DateTime.utc(2026, 2, 1, 12);
  final friday13 = DateTime.utc(2026, 3, 13, 15);

  DateTime parse(String input, {TimeLocale locale = TimeLocale.en}) =>
      parseUtc(input, locale: locale, now: now);

  TimeParseException failure(
    String input, {
    TimeLocale locale = TimeLocale.en,
  }) {
    try {
      parse(input, locale: locale);
    } on TimeParseException catch (e) {
      return e;
    }
    fail('"$input" was accepted');
  }

  group('ISO 8601', () {
    test('spec 4.2 examples convert to UTC', () {
      expect(parse('2026-03-13T15:00Z'), friday13);
      expect(parse('2026-03-13T10:00-05:00'), friday13);
    });

    test('other offset spellings, seconds and a space separator', () {
      expect(parse('2026-03-13T20:30+05:30'), friday13);
      expect(parse('2026-03-13T16:00+0100'), friday13);
      expect(parse('2026-03-13T17:00+02'), friday13);
      expect(parse('2026-03-13 15:00:00z'), friday13);
      expect(
        parse('2026-03-13T15:00:30.250Z'),
        DateTime.utc(2026, 3, 13, 15, 0, 30, 250),
      );
    });

    test('an offset across midnight changes the date', () {
      expect(parse('2026-01-15T19:00-06:00'), DateTime.utc(2026, 1, 16, 1));
    });

    test('a time without an offset is rejected', () {
      final e = failure('2026-03-13T15:00');
      expect(e, isA<MissingOffset>());
      expect(e.message, contains('no UTC offset'));
    });

    test('impossible fields are rejected', () {
      expect(failure('2026-02-30T15:00Z'), isA<NoSuchDate>());
      expect(failure('2026-03-13T24:00Z'), isA<UnreadableTime>());
      expect(failure('2026-03-13T15:60Z'), isA<UnreadableTime>());
    });

    test('the result is a UTC DateTime', () {
      expect(parse('2026-03-13T10:00-05:00').isUtc, isTrue);
    });
  });

  group('spoken style', () {
    test('spec 4.2 examples are read as UTC', () {
      expect(parse('Fri March 13 15:00'), friday13);
      expect(parse('Fr 13. März 15:00', locale: TimeLocale.de), friday13);
    });

    test('the formatters\' own output parses back', () {
      for (final locale in TimeLocale.values) {
        expect(
          parse(formatLong(friday13, locale: locale), locale: locale),
          friday13,
        );
        expect(
          parse(formatCompact(friday13, locale: locale), locale: locale),
          friday13,
        );
      }
    });

    test('names in either language, any case, either order', () {
      expect(parse('friday 13 march 2026 15:00 utc'), friday13);
      expect(parse('13. Mär. 2026, 15:00 Uhr'), friday13);
      expect(parse('Freitag, den 13. März um 15:00'), friday13);
      expect(parse('15:00 UTC on Friday, March 13th'), friday13);
      expect(
        parse('Thurs March 12 2026 9:05Z'),
        DateTime.utc(2026, 3, 12, 9, 5),
      );
      expect(parse('Sept 1 08:00'), DateTime.utc(2026, 9, 1, 8));
    });

    test('without a year, the next such date on or after today', () {
      expect(parse('Feb 1 00:00'), DateTime.utc(2026, 2, 1));
      expect(parse('Jan 31 23:00'), DateTime.utc(2027, 1, 31, 23));
      expect(parse('Feb 29 12:00'), DateTime.utc(2028, 2, 29, 12));
    });

    test('a zone other than UTC is not silently read as UTC', () {
      expect(failure('Fri March 13 15:00 CET'), isA<UnreadableTime>());
    });

    test('a date without a time is rejected', () {
      expect(failure('Fri March 13 2026'), isA<MissingTime>());
    });

    test('a date that does not exist is rejected', () {
      final e = failure('February 30 2026 10:00');
      expect(e, isA<NoSuchDate>());
      expect(e.message, 'February 30, 2026 does not exist');
      expect(
        failure('30. Februar 10:00', locale: TimeLocale.de).message,
        'Den 30. Februar gibt es nicht',
      );
    });

    test('ambiguous or duplicated parts are rejected', () {
      expect(failure('Ju 13 15:00'), isA<UnreadableTime>());
      expect(failure('March April 13 15:00'), isA<UnreadableTime>());
      expect(failure('March 13 15:00 16:00'), isA<UnreadableTime>());
      expect(failure('March 32 15:00'), isA<UnreadableTime>());
      expect(failure(''), isA<UnreadableTime>());
    });
  });

  group('weekday check', () {
    test('spec 4.5 vector', () {
      final e = failure('Thu March 13 2026');
      expect(e, isA<WeekdayMismatch>());
      expect(e.message, 'March 13, 2026 is a Friday');
    });

    test('German message', () {
      expect(
        failure('Do 13. März 2026 15:00', locale: TimeLocale.de).message,
        'Der 13. März 2026 ist ein Freitag',
      );
    });

    test('checked against the year chosen when none is given', () {
      final e = failure('Fri Jan 30 10:00') as WeekdayMismatch;
      expect(e.date, DateTime.utc(2027, 1, 30));
      expect(e.message, 'January 30, 2027 is a Saturday');
    });
  });
}
