// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  group('RRULE', rruleTests);
  final monday = DateTime.utc(2026, 3, 2, 15);
  DateTime day(int month, int d, [int hour = 15]) =>
      DateTime.utc(2026, month, d, hour);

  group('daily', () {
    test('every day, ended by count', () {
      final r = UtcRecurrence(frequency: RecurrenceFrequency.daily, count: 3);
      expect(r.occurrences(monday), [day(3, 2), day(3, 3), day(3, 4)]);
    });

    test('every N days, ended by an inclusive until', () {
      final r = UtcRecurrence(
        frequency: RecurrenceFrequency.daily,
        interval: 3,
        untilUtc: day(3, 11),
      );
      expect(r.occurrences(monday), [
        day(3, 2),
        day(3, 5),
        day(3, 8),
        day(3, 11),
      ]);
    });

    test('crosses month and year ends at the same UTC time', () {
      final r = UtcRecurrence(frequency: RecurrenceFrequency.daily, count: 3);
      expect(r.occurrences(DateTime.utc(2026, 12, 31, 23, 30)), [
        DateTime.utc(2026, 12, 31, 23, 30),
        DateTime.utc(2027, 1, 1, 23, 30),
        DateTime.utc(2027, 1, 2, 23, 30),
      ]);
    });
  });

  group('weekly', () {
    test('several weekdays, starting mid-week', () {
      final r = UtcRecurrence(
        frequency: RecurrenceFrequency.weekly,
        weekdays: {DateTime.monday, DateTime.wednesday, DateTime.friday},
        count: 5,
      );
      expect(r.occurrences(day(3, 4)), [
        day(3, 4),
        day(3, 6),
        day(3, 9),
        day(3, 11),
        day(3, 13),
      ]);
    });

    test('every N weeks counts weeks from the Monday of the start', () {
      final r = UtcRecurrence(
        frequency: RecurrenceFrequency.weekly,
        interval: 2,
        weekdays: {DateTime.monday, DateTime.thursday},
        untilUtc: day(3, 30),
      );
      expect(r.occurrences(day(3, 5)), [
        day(3, 5),
        day(3, 16),
        day(3, 19),
        day(3, 30),
      ]);
    });

    test('until falling between occurrences ends the series before it', () {
      final r = UtcRecurrence(
        frequency: RecurrenceFrequency.weekly,
        weekdays: {DateTime.monday},
        untilUtc: day(3, 16, 14),
      );
      expect(r.occurrences(monday), [day(3, 2), day(3, 9)]);
    });

    test('weekdays are UTC weekdays', () {
      final r = UtcRecurrence(
        frequency: RecurrenceFrequency.weekly,
        weekdays: {DateTime.monday},
        count: 2,
      );
      final occurrences = r.occurrences(day(3, 2, 1)).toList();
      expect(occurrences, [day(3, 2, 1), day(3, 9, 1)]);
      expect(
        localTime(occurrences.first, 'America/Chicago').weekday,
        DateTime.sunday,
      );
    });
  });

  test('an open-ended series is lazy and unbounded', () {
    final r = UtcRecurrence(
      frequency: RecurrenceFrequency.weekly,
      weekdays: {DateTime.monday},
    );
    expect(r.occurrences(monday).elementAt(52), DateTime.utc(2027, 3, 1, 15));
  });

  group('rejected', () {
    void rejects(UtcRecurrence Function() make) =>
        expect(make, throwsArgumentError);

    test('invalid rules', () {
      rejects(
        () => UtcRecurrence(frequency: RecurrenceFrequency.daily, interval: 0),
      );
      rejects(
        () => UtcRecurrence(frequency: RecurrenceFrequency.daily, count: 0),
      );
      rejects(
        () => UtcRecurrence(
          frequency: RecurrenceFrequency.daily,
          count: 2,
          untilUtc: monday,
        ),
      );
      rejects(
        () => UtcRecurrence(
          frequency: RecurrenceFrequency.daily,
          weekdays: {DateTime.monday},
        ),
      );
      rejects(() => UtcRecurrence(frequency: RecurrenceFrequency.weekly));
      rejects(
        () =>
            UtcRecurrence(frequency: RecurrenceFrequency.weekly, weekdays: {0}),
      );
    });

    test('a start that is not one of the weekdays', () {
      final r = UtcRecurrence(
        frequency: RecurrenceFrequency.weekly,
        weekdays: {DateTime.tuesday},
      );
      expect(() => r.occurrences(monday), throwsArgumentError);
    });

    test('an until before the start', () {
      final r = UtcRecurrence(
        frequency: RecurrenceFrequency.daily,
        untilUtc: day(3, 1),
      );
      expect(() => r.occurrences(monday), throwsArgumentError);
    });
  });

  group('spec 4.5 weekly series, Mondays 15:00 UTC', () {
    final mondays = UtcRecurrence(
      frequency: RecurrenceFrequency.weekly,
      weekdays: {DateTime.monday},
      count: 6,
    ).occurrences(monday).toList();
    String clock(DateTime t, String zone) {
      final l = localTime(t, zone);
      return '${l.month}-${l.day} ${l.hour}:00';
    }

    test('Chicago and Berlin local times', () {
      expect(
        [for (final t in mondays) clock(t, 'America/Chicago')],
        [
          '3-2 9:00',
          '3-9 10:00',
          '3-16 10:00',
          '3-23 10:00',
          '3-30 10:00',
          '4-6 10:00',
        ],
      );
      expect(
        [for (final t in mondays) clock(t, 'Europe/Berlin')],
        [
          '3-2 16:00',
          '3-9 16:00',
          '3-16 16:00',
          '3-23 16:00',
          '3-30 17:00',
          '4-6 17:00',
        ],
      );
    });

    test('six hours apart instead of seven between the switches', () {
      expect(
        [
          for (final t in mondays)
            (localTime(t, 'Europe/Berlin').offset -
                    localTime(t, 'America/Chicago').offset)
                .inHours,
        ],
        [7, 6, 6, 6, 7, 7],
      );
    });

    test('the series offset changes name the first occurrence that moves', () {
      final chicago = seriesOffsetChanges(mondays, 'America/Chicago');
      expect(
        [for (final c in chicago) (c.atUtc, c.before.inHours, c.after.inHours)],
        [(day(3, 9), -6, -5)],
      );
      final berlin = seriesOffsetChanges(mondays, 'Europe/Berlin');
      expect(
        [for (final c in berlin) (c.atUtc, c.before.inHours, c.after.inHours)],
        [(day(3, 30), 1, 2)],
      );
      expect(
        [for (final c in chicago) (c.beforeName, c.afterName)],
        [('CST', 'CDT')],
      );
      expect(
        [for (final c in berlin) (c.beforeName, c.afterName)],
        [('CET', 'CEST')],
      );
      expect(seriesOffsetChanges(mondays, 'Asia/Kolkata'), isEmpty);
    });
  });
}

void rruleTests() {
  test('daily, every N days, by count', () {
    expect(
      UtcRecurrence(frequency: RecurrenceFrequency.daily, count: 3).toRrule(),
      'RRULE:FREQ=DAILY;INTERVAL=1;COUNT=3',
    );
    expect(
      UtcRecurrence(
        frequency: RecurrenceFrequency.daily,
        interval: 3,
      ).toRrule(),
      'RRULE:FREQ=DAILY;INTERVAL=3',
    );
  });

  test('weekly on several weekdays, until an instant in UTC', () {
    expect(
      UtcRecurrence(
        frequency: RecurrenceFrequency.weekly,
        interval: 2,
        weekdays: {DateTime.friday, DateTime.monday, DateTime.sunday},
        untilUtc: DateTime.utc(2026, 3, 30, 23, 59, 59, 999),
      ).toRrule(),
      'RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,FR,SU;UNTIL=20260330T235959Z',
    );
  });
}
