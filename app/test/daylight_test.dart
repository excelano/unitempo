// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/state/settings.dart';
import 'package:unitempo/ui/views/daylight.dart';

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
}
