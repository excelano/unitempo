// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/state/locator.dart';
import 'package:unitempo/state/settings.dart';

const _houston = (latitude: 29.7604, longitude: -95.3698);

void main() {
  test('a reading fills the place while daylight is on', () async {
    final settings = Settings()..daylight = true;
    await Locator(settings, read: ({required ask}) async => _houston).refresh();
    expect(settings.place, const Place(29.76, -95.37));
  });

  test('nothing is read while daylight is off', () async {
    final settings = Settings();
    await Locator(
      settings,
      read: ({required ask}) async => throw StateError('read while off'),
    ).refresh();
    expect(settings.place, isNull);
  });

  test('typed coordinates are not replaced', () async {
    final settings = Settings()
      ..daylight = true
      ..place = const Place(52.52, 13.40, pinned: true);
    await Locator(settings, read: ({required ask}) async => _houston).refresh();
    expect(settings.place, const Place(52.52, 13.40, pinned: true));
  });

  test('no reading keeps the last place and says so', () async {
    final settings = Settings()
      ..daylight = true
      ..place = const Place(29.76, -95.37);
    final locator = Locator(settings, read: ({required ask}) async => null);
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
    final locator = Locator(settings, read: ({required ask}) async => null);
    await locator.refresh();
    expect(settings.place, isNull);
    expect(locator.unavailable, isTrue);
  });

  test('a reading after none clears unavailable', () async {
    final settings = Settings()..daylight = true;
    var reading = false;
    final locator = Locator(
      settings,
      read: ({required ask}) async => reading ? _houston : null,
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
      read: ({required ask}) async {
        settings.daylight = false;
        return _houston;
      },
    ).refresh();
    expect(settings.place, isNull);
  });

  test(
    'a refresh at launch or on return does not ask for permission',
    () async {
      final settings = Settings()..daylight = true;
      bool? asked;
      await Locator(
        settings,
        read: ({required ask}) async {
          asked = ask;
          return _houston;
        },
      ).refresh();
      expect(asked, isFalse);
    },
  );

  test('choosing the device asks for permission and replaces typed '
      'coordinates', () async {
    final settings = Settings()
      ..daylight = true
      ..place = const Place(52.52, 13.40, pinned: true);
    bool? asked;
    await Locator(
      settings,
      read: ({required ask}) async {
        asked = ask;
        return _houston;
      },
    ).useDevice();
    expect(asked, isTrue);
    expect(settings.place, const Place(29.76, -95.37));
  });

  test('choosing the device without a reading keeps the typed coordinates '
      'as entered', () async {
    final settings = Settings()
      ..daylight = true
      ..place = const Place(52.52, 13.40, pinned: true);
    final locator = Locator(settings, read: ({required ask}) async => null);
    await locator.useDevice();
    expect(settings.place, const Place(52.52, 13.40, pinned: true));
    expect(locator.unavailable, isTrue);
  });
}
