// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/src/time/windows_zones.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  group('zone names', zoneNames);
  test(
    'every Windows zone name resolves, with or without Exchange\'s prefix',
    () {
      for (final name in windowsZones.keys) {
        expect(
          () => localTime(DateTime.utc(2026), name),
          returnsNormally,
          reason: name,
        );
      }
      expect(
        utcFromWallClock(
          DateTime.utc(2026, 12, 2, 13),
          'central standard time',
        ),
        DateTime.utc(2026, 12, 2, 19),
      );
      expect(
        utcFromWallClock(
          DateTime.utc(2026, 12, 2, 13),
          'tzone://Microsoft/Utc',
        ),
        DateTime.utc(2026, 12, 2, 13),
      );
    },
  );
  group('localDayStart', () {
    test('midnight in Chicago, with the offset of the day', () {
      expect(
        localDayStart(DateTime.utc(2026, 3, 11), 'America/Chicago'),
        DateTime.utc(2026, 3, 11, 5),
      );
      expect(
        localDayStart(DateTime.utc(2026, 3, 7), 'America/Chicago'),
        DateTime.utc(2026, 3, 7, 6),
      );
    });

    test('east of UTC the day starts the evening before', () {
      expect(
        localDayStart(DateTime.utc(2026, 3, 11), 'Pacific/Auckland'),
        DateTime.utc(2026, 3, 10, 11),
      );
    });

    test('a day whose midnight does not exist starts at the change', () {
      const zone = 'America/Havana';
      final start = localDayStart(DateTime.utc(2026, 3, 8), zone);
      final local = localTime(start, zone);
      expect((local.year, local.month, local.day), (2026, 3, 8));
      expect(
        localTime(start.subtract(const Duration(minutes: 1)), zone).day,
        7,
      );
    });
  });
  group('wall clock to UTC', () {
    test('a Houston morning in December is 15:00 UTC', () {
      expect(
        utcFromWallClock(DateTime(2026, 12, 6, 9), 'America/Chicago'),
        DateTime.utc(2026, 12, 6, 15),
      );
      expect(
        utcFromWallClock(
          DateTime(2026, 12, 6, 9),
          'America/Chicago',
        ).runtimeType,
        DateTime.utc(2026).runtimeType,
      );
    });
    test('the same wall clock in July is an hour earlier in UTC', () {
      expect(
        utcFromWallClock(DateTime(2026, 7, 6, 9), 'America/Chicago'),
        DateTime.utc(2026, 7, 6, 14),
      );
    });
    test('Berlin and Kolkata', () {
      expect(
        utcFromWallClock(DateTime(2026, 3, 13, 16), 'Europe/Berlin'),
        DateTime.utc(2026, 3, 13, 15),
      );
      expect(
        utcFromWallClock(DateTime(2026, 3, 13, 20, 30), 'Asia/Kolkata'),
        DateTime.utc(2026, 3, 13, 15),
      );
    });
    test('an unknown zone is refused', () {
      expect(
        () => utcFromWallClock(DateTime(2026), 'Mars/Olympus_Mons'),
        throwsArgumentError,
      );
    });
  });
  group('spec 4.5 day offset', () {
    final vectors = [
      (
        DateTime.utc(2026, 1, 16, 1),
        'America/Chicago',
        (2026, 1, 15, 19, 0),
        -1,
      ),
      (
        DateTime.utc(2026, 3, 13, 0),
        'America/Chicago',
        (2026, 3, 12, 19, 0),
        -1,
      ),
      (
        DateTime.utc(2026, 3, 12, 20),
        'Pacific/Auckland',
        (2026, 3, 13, 9, 0),
        1,
      ),
      (
        DateTime.utc(2026, 3, 12, 22, 30),
        'Asia/Kolkata',
        (2026, 3, 13, 4, 0),
        1,
      ),
    ];
    for (final (utc, zone, wall, flag) in vectors) {
      test('$zone ${formatIso(utc)}', () {
        final local = localTime(utc, zone);
        expect((
          local.year,
          local.month,
          local.day,
          local.hour,
          local.minute,
        ), wall);
        expect(local.dayOffset, flag);
        expect(dayOffset(utc, zone), flag);
      });
    }
  });

  test('same date gives no offset', () {
    expect(dayOffset(DateTime.utc(2026, 3, 13, 15), 'America/Chicago'), 0);
    expect(dayOffset(DateTime.utc(2026, 3, 13, 15), 'UTC'), 0);
  });

  test('local time carries the weekday and the UTC offset', () {
    final local = localTime(DateTime.utc(2026, 1, 16, 1), 'America/Chicago');
    expect(local.weekday, DateTime.thursday);
    expect(local.offset, const Duration(hours: -6));
    expect(
      localTime(DateTime.utc(2026, 3, 12, 22, 30), 'Asia/Kolkata').offset,
      const Duration(hours: 5, minutes: 30),
    );
  });

  test('an unknown zone is an argument error', () {
    expect(
      () => dayOffset(DateTime.utc(2026), 'Mars/Olympus_Mons'),
      throwsArgumentError,
    );
  });

  group('spec 4.5 offset changes in 2026', () {
    final from = DateTime.utc(2026), to = DateTime.utc(2027);
    const h = Duration(hours: 1);
    final vectors = {
      'America/Chicago': [
        (DateTime.utc(2026, 3, 8, 8), h * -6, h * -5),
        (DateTime.utc(2026, 11, 1, 7), h * -5, h * -6),
      ],
      'Europe/Berlin': [
        (DateTime.utc(2026, 3, 29, 1), h * 1, h * 2),
        (DateTime.utc(2026, 10, 25, 1), h * 2, h * 1),
      ],
      'Australia/Sydney': [
        (DateTime.utc(2026, 4, 4, 16), h * 11, h * 10),
        (DateTime.utc(2026, 10, 3, 16), h * 10, h * 11),
      ],
    };
    vectors.forEach((zone, expected) {
      test(zone, () {
        expect([
          for (final c in offsetChanges(zone, from, to))
            (c.atUtc, c.before, c.after),
        ], expected);
      });
    });
  });

  test('offset changes: none in a zone without daylight saving', () {
    expect(
      offsetChanges('Asia/Kolkata', DateTime.utc(2026), DateTime.utc(2027)),
      isEmpty,
    );
    expect(
      offsetChanges('UTC', DateTime.utc(2026), DateTime.utc(2027)),
      isEmpty,
    );
  });

  test('offset changes: the range includes its start and excludes its end', () {
    final change = DateTime.utc(2026, 3, 8, 8);
    expect(
      offsetChanges(
        'America/Chicago',
        change,
        change.add(const Duration(minutes: 1)),
      ),
      hasLength(1),
    );
    expect(
      offsetChanges('America/Chicago', DateTime.utc(2026), change),
      isEmpty,
    );
  });
}

void zoneNames() {
  test('a zone\'s abbreviation and offset at an instant', () {
    final winter = DateTime.utc(2026, 1, 15, 12);
    final summer = DateTime.utc(2026, 7, 15, 12);
    expect(zoneAbbreviation('America/Chicago', winter), 'CST');
    expect(zoneAbbreviation('America/Chicago', summer), 'CDT');
    expect(zoneOffset('America/Chicago', summer), 'UTC−5');
    expect(zoneAbbreviation('Asia/Kolkata', winter), 'IST');
    expect(zoneOffset('Asia/Kolkata', winter), 'UTC+5:30');
    expect(zoneAbbreviation('America/Argentina/Buenos_Aires', winter), 'UTC−3');
    expect(zoneAbbreviation('UTC', winter), 'UTC');
    expect(zoneOffset('UTC', winter), 'UTC');
  });

  test('city of a zone', () {
    expect(zoneCity('America/Chicago'), 'Chicago');
    expect(zoneCity('America/New_York'), 'New York');
    expect(zoneCity('America/Argentina/Buenos_Aires'), 'Buenos Aires');
    expect(zoneCity('UTC'), 'UTC');
  });

  test('zones match by name or by their city', () {
    expect(zonesMatching('chicago'), contains('America/Chicago'));
    expect(zonesMatching('new york'), contains('America/New_York'));
    expect(zonesMatching(''), isEmpty);
  });

  test('zone list is sorted and holds the common zones', () {
    final zones = ianaZones();
    expect(zones, containsAll(['America/Chicago', 'Asia/Kolkata', 'UTC']));
    expect(zones, orderedEquals([...zones]..sort()));
  });

  test('utcFromExistingWallClock refuses a time the clocks skip', () {
    expect(
      utcFromExistingWallClock(
        DateTime.utc(2026, 11, 27, 18),
        'America/Chicago',
      ),
      DateTime.utc(2026, 11, 28),
    );
    expect(
      utcFromExistingWallClock(
        DateTime.utc(2027, 3, 14, 2, 30),
        'America/Chicago',
      ),
      isNull,
    );
    expect(
      utcFromExistingWallClock(
        DateTime.utc(2026, 11, 1, 1, 30),
        'America/Chicago',
      ),
      DateTime.utc(2026, 11, 1, 6, 30),
    );
  });
}
