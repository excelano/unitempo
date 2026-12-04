// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  test('a weekly UTC rule reads as written', () {
    final r = writableRule(
      'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE;COUNT=8',
      firstStartUtc: DateTime.utc(2026, 3, 2, 15),
    )!;
    expect(
      (r.frequency, r.interval, r.count),
      (RecurrenceFrequency.weekly, 2, 8),
    );
    expect(r.weekdays, {DateTime.monday, DateTime.wednesday});
  });

  test('a daily UTC rule ending at a UTC instant keeps it', () {
    final r = writableRule(
      'FREQ=DAILY;UNTIL=20260320T150000Z',
      firstStartUtc: DateTime.utc(2026, 3, 2, 15),
    )!;
    expect(r.frequency, RecurrenceFrequency.daily);
    expect(r.untilUtc, DateTime.utc(2026, 3, 20, 15));
  });

  test('a Chicago Monday 19:00 weekly becomes Tuesday in UTC', () {
    final r = writableRule(
      'FREQ=WEEKLY;BYDAY=MO',
      firstStartUtc: DateTime.utc(2026, 12, 8, 1),
      zone: 'America/Chicago',
    )!;
    expect(r.weekdays, {DateTime.tuesday});
  });

  test('the weekdays of a zoned rule shift at the occurrence given', () {
    final r = writableRule(
      'FREQ=WEEKLY;BYDAY=MO,FR',
      firstStartUtc: DateTime.utc(2026, 7, 6, 23, 30),
      zone: 'America/Chicago',
      nextStartUtc: DateTime.utc(2026, 12, 8, 0, 30),
    )!;
    expect(r.weekdays, {DateTime.tuesday, DateTime.saturday});
  });

  test('the weekdays shift at the series\' own time on the day given, '
      'whatever the time of day given', () {
    final r = writableRule(
      'FREQ=WEEKLY;BYDAY=TU',
      firstStartUtc: DateTime.utc(2026, 12, 15, 16),
      zone: 'America/Chicago',
      nextStartUtc: DateTime.utc(2026, 12, 14),
    )!;
    expect(r.weekdays, {DateTime.tuesday});
  });

  test('a local UNTIL date keeps its last local occurrence', () {
    final r = writableRule(
      'FREQ=DAILY;UNTIL=20270301',
      firstStartUtc: DateTime.utc(2027, 2, 1, 3),
      zone: 'America/Chicago',
    )!;
    expect(r.untilUtc, DateTime.utc(2027, 3, 2, 5, 59, 59));
  });

  test('a local UNTIL date-time is read in the zone', () {
    final r = writableRule(
      'FREQ=DAILY;UNTIL=20270301T090000',
      firstStartUtc: DateTime.utc(2027, 2, 1, 15),
      zone: 'America/Chicago',
    )!;
    expect(r.untilUtc, DateTime.utc(2027, 3, 1, 15));
  });

  test('monthly, yearly, hourly, BYSETPOS and ordinal BYDAY cannot be '
      'written', () {
    for (final rule in [
      'FREQ=MONTHLY;BYDAY=2TU',
      'FREQ=WEEKLY;BYDAY=MO;BYSETPOS=1',
      'FREQ=YEARLY',
      'FREQ=HOURLY',
      'FREQ=WEEKLY;BYDAY=1MO',
      'FREQ=DAILY;BYHOUR=9,17',
    ]) {
      expect(
        writableRule(rule, firstStartUtc: DateTime.utc(2026)),
        isNull,
        reason: rule,
      );
    }
  });

  test('a weekly rule without BYDAY repeats on the first day', () {
    final r = writableRule(
      'FREQ=WEEKLY',
      firstStartUtc: DateTime.utc(2026, 3, 4, 15),
    )!;
    expect(r.weekdays, {DateTime.wednesday});
  });

  test('a series knows whether it follows a zone', () {
    final rule = SeriesRule(
      startUtc: DateTime.utc(2026, 3, 2, 15),
      endUtc: DateTime.utc(2026, 3, 2, 16),
      recurrence: null,
      zone: 'Europe/Berlin',
    );
    expect(rule.zoned, isTrue);
    expect(rule.cancelled, isEmpty);
  });
}
