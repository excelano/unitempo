// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/state/locator.dart';
import 'package:unitempo/state/settings.dart';

const _houston = (latitude: 29.7604, longitude: -95.3698);

void main() {
  test('a reading fills the place while daylight is on', () async {
    final settings = Settings()..daylight = true;
    await Locator(settings, read: () async => _houston).refresh();
    expect(settings.place, const Place(29.76, -95.37));
  });

  test('nothing is read while daylight is off', () async {
    final settings = Settings();
    await Locator(
      settings,
      read: () async => throw StateError('read while off'),
    ).refresh();
    expect(settings.place, isNull);
  });

  test('typed coordinates are not replaced', () async {
    final settings = Settings()
      ..daylight = true
      ..place = const Place(52.52, 13.40, pinned: true);
    await Locator(settings, read: () async => _houston).refresh();
    expect(settings.place, const Place(52.52, 13.40, pinned: true));
  });

  test('no reading keeps the last place and says so', () async {
    final settings = Settings()
      ..daylight = true
      ..place = const Place(29.76, -95.37);
    final locator = Locator(settings, read: () async => null);
    await locator.refresh();
    expect(settings.place, const Place(29.76, -95.37));
    expect(locator.unavailable, isTrue);
  });

  test('off and on again without a reading leaves no place', () async {
    final settings = Settings()
      ..daylight = true
      ..place = const Place(29.76, -95.37)
      ..daylight = false
      ..daylight = true;
    final locator = Locator(settings, read: () async => null);
    await locator.refresh();
    expect(settings.place, isNull);
    expect(locator.unavailable, isTrue);
  });

  test('a reading after none clears unavailable', () async {
    final settings = Settings()..daylight = true;
    var reading = false;
    final locator = Locator(
      settings,
      read: () async => reading ? _houston : null,
    );
    await locator.refresh();
    reading = true;
    await locator.refresh();
    expect(locator.unavailable, isFalse);
  });

  test('a reading that arrives after daylight is off is dropped', () async {
    final settings = Settings()..daylight = true;
    await Locator(
      settings,
      read: () async {
        settings.daylight = false;
        return _houston;
      },
    ).refresh();
    expect(settings.place, isNull);
  });
}
