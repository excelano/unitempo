// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  List<(DateTime, DateTime)> hours(
    String zone,
    DateTime from,
    DateTime to, {
    int startMinute = 9 * 60,
    int endMinute = 17 * 60,
  }) => [
    for (final band in workingHoursBetween(
      zone,
      from,
      to,
      startMinute: startMinute,
      endMinute: endMinute,
    ))
      (band.start, band.end),
  ];

  DateTime utc(int month, int day, [int hour = 0, int minute = 0]) =>
      DateTime.utc(2026, month, day, hour, minute);

  test('09:00 to 17:00 on their clock, in UTC', () {
    expect(hours('Europe/Berlin', utc(11, 25), utc(11, 26)), [
      (utc(11, 25, 8), utc(11, 25, 16)),
    ]);
  });

  test('move on their own daylight-saving dates', () {
    expect(hours('Europe/Berlin', utc(3, 27), utc(3, 28)), [
      (utc(3, 27, 8), utc(3, 27, 16)),
    ]);
    expect(hours('Europe/Berlin', utc(3, 30), utc(3, 31)), [
      (utc(3, 30, 7), utc(3, 30, 15)),
    ]);
  });

  test('fall on their Monday to Friday, not the UTC weekdays', () {
    expect(hours('Europe/Berlin', utc(11, 28), utc(11, 29)), isEmpty);
    expect(hours('Asia/Tokyo', utc(11, 27), utc(11, 28)), [
      (utc(11, 27, 0), utc(11, 27, 8)),
    ]);
    expect(hours('Asia/Tokyo', utc(11, 29), utc(11, 30)), isEmpty);
    expect(hours('America/Los_Angeles', utc(11, 28), utc(11, 29)), [
      (utc(11, 28, 0), utc(11, 28, 1)),
    ]);
  });

  test('hours that end before they start run past their midnight', () {
    expect(
      hours(
        'UTC',
        utc(11, 23),
        utc(11, 24),
        startMinute: 22 * 60,
        endMinute: 6 * 60,
      ),
      [(utc(11, 23, 22), utc(11, 24))],
    );
    expect(
      hours(
        'UTC',
        utc(11, 24),
        utc(11, 25),
        startMinute: 22 * 60,
        endMinute: 6 * 60,
      ),
      [(utc(11, 24), utc(11, 24, 6)), (utc(11, 24, 22), utc(11, 25))],
    );
  });

  test('take minutes as well as hours', () {
    expect(
      hours(
        'Asia/Kolkata',
        utc(11, 25),
        utc(11, 26),
        startMinute: 9 * 60 + 30,
        endMinute: 18 * 60,
      ),
      [(utc(11, 25, 4), utc(11, 25, 12, 30))],
    );
  });
}
