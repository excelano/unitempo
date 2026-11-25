// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/ui/days.dart';

void main() {
  test('UTC days start at 00:00 UTC', () {
    const frame = DayFrame.utc();
    expect(frame.start(DateTime.utc(2026, 3, 11)), DateTime.utc(2026, 3, 11));
    expect(frame.minutes(DateTime.utc(2026, 3, 11)), 1440);
    expect(
      frame.dayOf(DateTime.utc(2026, 11, 25, 3, 35)),
      DateTime.utc(2026, 11, 25),
    );
  });

  test('local days follow the zone, through daylight saving', () {
    const frame = DayFrame.local('America/Chicago');
    expect(
      frame.start(DateTime.utc(2026, 3, 11)),
      DateTime.utc(2026, 3, 11, 5),
    );
    expect(frame.end(DateTime.utc(2026, 3, 11)), DateTime.utc(2026, 3, 12, 5));
    expect(frame.minutes(DateTime.utc(2026, 3, 8)), 23 * 60);
    expect(frame.minutes(DateTime.utc(2026, 11, 1)), 25 * 60);
    expect(
      frame.dayOf(DateTime.utc(2026, 11, 25, 3, 35)),
      DateTime.utc(2026, 11, 24),
    );
  });
}
