// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/state/settings.dart';
import 'package:unitempo/ui/days.dart';
import 'package:unitempo/ui/views/daylight.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  test('a UTC day in Houston', () {
    final marks = daylightMarks(
      const Place(29.76, -95.37),
      DateTime.utc(2026, 11, 1),
      DateTime.utc(2026, 11, 2),
      60,
    );
    expect(marks.bands, hasLength(1));
    expect(marks.bands.single.$1, closeTo(754.6, 0.1));
    expect(marks.bands.single.$2, closeTo(1415.6, 0.1));
    expect(marks.noons, hasLength(1));
    expect(marks.noons.single, closeTo(1085.1, 0.1));
  });

  test('a local day of 23 or 25 hours places daylight from its own start', () {
    const frame = DayFrame.local('America/Chicago');
    for (final (date, hours) in [
      (DateTime.utc(2027, 3, 14), 23),
      (DateTime.utc(2026, 11, 1), 25),
    ]) {
      final start = frame.start(date);
      final end = frame.end(date);
      expect(end.difference(start), Duration(hours: hours));
      final sun = sunDay(date, 29.76, -95.37);
      double y(DateTime at) => at.difference(start).inSeconds / 60;
      final marks = daylightMarks(const Place(29.76, -95.37), start, end, 60);
      expect(marks.bands, hasLength(1), reason: '$date');
      expect(marks.bands.single.$1, closeTo(y(sun.sunrise!), 0.1));
      expect(marks.bands.single.$2, closeTo(y(sun.sunset!), 0.1));
      expect(marks.bands.single.$2, lessThan(hours * 60));
      expect(marks.noons.single, closeTo(y(sun.noon), 0.1));
    }
  });
}
