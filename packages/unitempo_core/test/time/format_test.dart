// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  group('more formats', moreFormats);
  final friday13 = DateTime.utc(2026, 3, 13, 15);

  group('spec 4.1 table', () {
    test('long', () {
      expect(formatLong(friday13), 'Friday, March 13 · 15:00 UTC');
      expect(
        formatLong(friday13, locale: TimeLocale.de),
        'Freitag, 13. März · 15:00 UTC',
      );
    });

    test('compact', () {
      expect(formatCompact(friday13), 'Fri 13 Mar 15:00Z');
      expect(
        formatCompact(friday13, locale: TimeLocale.de),
        'Fr 13. Mär 15:00Z',
      );
    });

    test('ISO 8601', () {
      expect(formatIso(friday13), '2026-03-13T15:00Z');
    });
  });

  test('a local DateTime is formatted as its UTC instant', () {
    final local = DateTime.utc(2026, 3, 13, 15).toLocal();
    expect(formatIso(local), '2026-03-13T15:00Z');
    expect(formatCompact(local), 'Fri 13 Mar 15:00Z');
  });

  test('single-digit fields are padded in times, not in days', () {
    final instant = DateTime.utc(2026, 1, 5, 0, 7);
    expect(formatLong(instant), 'Monday, January 5 · 00:07 UTC');
    expect(
      formatLong(instant, locale: TimeLocale.de),
      'Montag, 5. Januar · 00:07 UTC',
    );
    expect(formatCompact(instant), 'Mon 5 Jan 00:07Z');
    expect(formatIso(instant), '2026-01-05T00:07Z');
  });

  test('ISO keeps seconds when the instant has them', () {
    expect(
      formatIso(DateTime.utc(2026, 3, 13, 15, 0, 30)),
      '2026-03-13T15:00:30Z',
    );
  });

  test('every German name', () {
    final weekdays = [
      for (var d = 2; d <= 8; d++)
        formatCompact(
          DateTime.utc(2026, 3, d),
          locale: TimeLocale.de,
        ).split(' ').first,
    ];
    expect(weekdays, ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So']);
    final months = [
      for (var m = 1; m <= 12; m++)
        formatLong(
          DateTime.utc(2026, m, 1),
          locale: TimeLocale.de,
        ).split(' ')[2],
    ];
    expect(months, [
      'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', //
      'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember',
    ]);
  });
}

void moreFormats() {
  final friday13 = DateTime.utc(2026, 3, 13, 15);

  test('date, clock and long date', () {
    expect(formatDate(friday13), 'Fri 13 Mar 2026');
    expect(formatDate(friday13, locale: TimeLocale.de), 'Fr 13. Mär 2026');
    expect(formatClock(DateTime.utc(2026, 3, 13, 7, 5)), '07:05');
    expect(formatLongDate(friday13), 'Friday, March 13');
    expect(formatLongDate(friday13, year: true), 'Friday, March 13, 2026');
    expect(
      formatLongDate(friday13, locale: TimeLocale.de, year: true),
      'Freitag, 13. März 2026',
    );
    expect(
      formatLongDate(friday13, locale: TimeLocale.de),
      'Freitag, 13. März',
    );
  });

  test('local time and day offset labels', () {
    final houston = localTime(DateTime.utc(2026, 1, 16, 1), 'America/Chicago');
    expect(formatLocal(houston), 'Thu 19:00');
    expect(formatLocal(houston, locale: TimeLocale.de), 'Do 19:00');
    expect(formatDayOffset(-1), '−1d');
    expect(formatDayOffset(1), '+1d');
    expect(formatDayOffset(0), '');
  });

  test('spec 6.3 courtesy line', () {
    expect(
      courtesyLine(friday13),
      'Scheduled for 15:00 UTC on Friday, March 13. '
      'Your calendar shows this in your local time.',
    );
    expect(
      courtesyLine(friday13, locale: TimeLocale.de),
      'Geplant für 15:00 UTC am Freitag, 13. März. '
      'Ihr Kalender zeigt den Termin in Ihrer Ortszeit an.',
    );
  });

  test('a courtesy line is known in either language, whatever its time', () {
    final later = DateTime.utc(2027, 7, 1, 9, 30);
    expect(isCourtesyLine(courtesyLine(later)), isTrue);
    expect(isCourtesyLine(courtesyLine(later, locale: TimeLocale.de)), isTrue);
    expect(isCourtesyLine('  ${courtesyLine(later)}\n'), isTrue);
    expect(isCourtesyLine('Scheduled for lunch.'), isFalse);
    expect(
      isCourtesyLine('${courtesyLine(later)} Bring the numbers.'),
      isFalse,
    );
  });

  group('the line to say with local times', () {
    final friday13 = DateTime.utc(2026, 3, 13, 15);

    test('names each zone by its city, in the order given', () {
      expect(
        formatLongWithZones(friday13, ['America/Chicago', 'Europe/Berlin']),
        'Friday, March 13 · 15:00 UTC (10:00 Chicago, 16:00 Berlin)',
      );
      expect(
        formatLongWithZones(friday13, [
          'America/Chicago',
          'Europe/Berlin',
        ], locale: TimeLocale.de),
        'Freitag, 13. März · 15:00 UTC (10:00 Chicago, 16:00 Berlin)',
      );
    });

    test('gives the weekday where the local date is not the UTC date', () {
      final late = DateTime.utc(2026, 3, 13, 20, 30);
      expect(
        formatLongWithZones(late, ['America/Los_Angeles', 'Asia/Kolkata']),
        'Friday, March 13 · 20:30 UTC (13:30 Los Angeles, Sat 02:00 Kolkata)',
      );
      expect(
        formatLongWithZones(late, ['Asia/Kolkata'], locale: TimeLocale.de),
        'Freitag, 13. März · 20:30 UTC (Sa 02:00 Kolkata)',
      );
    });

    test('names a zone once, and with none is the line to say', () {
      expect(
        formatLongWithZones(friday13, ['Europe/Berlin', 'Europe/Berlin']),
        'Friday, March 13 · 15:00 UTC (16:00 Berlin)',
      );
      expect(formatLongWithZones(friday13, const []), formatLong(friday13));
    });
  });
}
