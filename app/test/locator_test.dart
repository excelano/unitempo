// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:unitempo/state/locator.dart';
import 'package:unitempo/state/settings.dart';

const _houston = (latitude: 29.7604, longitude: -95.3698);
const _berlin = (latitude: 52.52, longitude: 13.40);

/// A device whose position request never answers, as GeoClue without an
/// agent does.
class _SilentDevice extends GeolocatorPlatform {
  var requests = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) {
    requests++;
    return Completer<Position>().future;
  }
}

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

  testWidgets('a device that never answers holds one request, however often '
      'it is read', (tester) async {
    final device = _SilentDevice();
    GeolocatorPlatform.instance = device;
    for (var i = 0; i < 3; i++) {
      final reading = readDeviceLocation(ask: false);
      await tester.pump(const Duration(seconds: 11));
      expect(await reading, isNull);
    }
    expect(device.requests, 1);
  });

  test('a refresh while a reading is out shares it', () async {
    final settings = Settings()..daylight = true;
    final device = Completer<({double latitude, double longitude})?>();
    var reads = 0;
    final locator = Locator(
      settings,
      read: ({required ask}) {
        reads++;
        return device.future;
      },
    );
    final first = locator.refresh();
    final second = locator.refresh();
    device.complete(_houston);
    await Future.wait([first, second]);
    expect(reads, 1);
    expect(settings.place, const Place(29.76, -95.37));
  });

  test(
    'choosing the device twice while it is asked shares the reading',
    () async {
      final settings = Settings()..daylight = true;
      final device = Completer<({double latitude, double longitude})?>();
      var reads = 0;
      final locator = Locator(
        settings,
        read: ({required ask}) {
          reads++;
          return device.future;
        },
      );
      final first = locator.useDevice();
      final second = locator.useDevice();
      device.complete(_houston);
      await Future.wait([first, second]);
      expect(reads, 1);
    },
  );

  test('a reading that finishes after a newer one is dropped', () async {
    final settings = Settings()..daylight = true;
    final older = Completer<({double latitude, double longitude})?>();
    final newer = Completer<({double latitude, double longitude})?>();
    final locator = Locator(
      settings,
      read: ({required ask}) => ask ? newer.future : older.future,
    );
    final refresh = locator.refresh();
    final chosen = locator.useDevice();
    newer.complete(_houston);
    await chosen;
    older.complete(_berlin);
    await refresh;
    expect(settings.place, const Place(29.76, -95.37));
    expect(locator.unavailable, isFalse);

    final stale = Completer<({double latitude, double longitude})?>();
    final fresh = Completer<({double latitude, double longitude})?>();
    final second = Locator(
      settings,
      read: ({required ask}) => ask ? fresh.future : stale.future,
    );
    final late = second.refresh();
    final now = second.useDevice();
    fresh.complete(_berlin);
    await now;
    stale.complete(null);
    await late;
    expect(second.unavailable, isFalse);
  });

  test('a reading out is reported until it ends', () async {
    final settings = Settings()..daylight = true;
    final device = Completer<({double latitude, double longitude})?>();
    final locator = Locator(settings, read: ({required ask}) => device.future);
    final seen = <bool>[];
    locator.addListener(() => seen.add(locator.reading));
    expect(locator.reading, isFalse);
    final refresh = locator.refresh();
    expect(locator.reading, isTrue);
    device.complete(_houston);
    await refresh;
    expect(locator.reading, isFalse);
    expect(seen.first, isTrue);
    expect(seen.last, isFalse);
  });
}
