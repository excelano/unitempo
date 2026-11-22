// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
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
