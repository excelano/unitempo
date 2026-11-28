// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

import 'settings.dart';

typedef ReadLocation = Future<({double latitude, double longitude})?> Function({
  required bool ask,
});

/// The device's position request still waiting for an answer.
Future<Position>? _position;

/// The device's position, or null when it is off, refused or takes longer
/// than ten seconds. Permission is asked for only when [ask] is set, since
/// on Android the dialog itself brings the app back to the front.
/// GeoClue without an agent never answers, and neither a time limit here nor
/// geolocator's own ends that request on Linux, so a request still waiting
/// is waited on again rather than joined by another. On Android the
/// platform's own location manager answers, since Play services' fused
/// provider puts up its Location Accuracy screen when that is off, and
/// closing it brings the app back to the front, which reads again.
Future<({double latitude, double longitude})?> readDeviceLocation({
  required bool ask,
}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && ask) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    final position =
        await (_position ??= Geolocator.getCurrentPosition(
          locationSettings: Platform.isAndroid
              ? AndroidSettings(
                  accuracy: LocationAccuracy.low,
                  forceLocationManager: true,
                )
              : const LocationSettings(accuracy: LocationAccuracy.low),
        ).whenComplete(() => _position = null)).timeout(
          const Duration(seconds: 10),
        );
    return (latitude: position.latitude, longitude: position.longitude);
  } catch (_) {
    return null;
  }
}

/// Keeps the daylight guide's place at the device's location while the
/// setting is on and the place was not entered by hand.
class Locator extends ChangeNotifier {
  Locator(this._settings, {this._read = readDeviceLocation});

  final Settings _settings;
  final ReadLocation _read;
  bool _unavailable = false;

  /// The reading out, whether it asks for permission, and how many have
  /// been started, so that only the newest one is taken.
  Future<void>? _reading;
  bool _asking = false;
  int _started = 0;

  /// Whether the last reading gave no location.
  bool get unavailable => _unavailable;

  /// Whether the device is being asked.
  bool get reading => _reading != null;

  /// Reads the device again at launch and on return, without asking for
  /// permission, unless the place was entered by hand. A reading already out
  /// is shared.
  Future<void> refresh() async {
    if (!_follows) return;
    await (_reading ?? _start(ask: false));
  }

  /// Reads the device at the user's request, asking for permission. An
  /// entered place is replaced only once the device gives one. A reading
  /// already out is shared only if it asks too.
  Future<void> useDevice() async {
    if (!_settings.daylight) return;
    final reading = _reading;
    await (reading != null && _asking ? reading : _start(ask: true));
  }

  Future<void> _start({required bool ask}) {
    final number = ++_started;
    _asking = ask;
    final reading = _reading = _read(ask: ask).then((reading) {
      if (number != _started) return;
      _reading = null;
      if (ask ? _settings.daylight : _follows) _take(reading);
      notifyListeners();
    });
    notifyListeners();
    return reading;
  }

  void _take(({double latitude, double longitude})? reading) {
    if (reading != null) {
      _settings.place = Place(reading.latitude, reading.longitude);
    }
    if (_unavailable != (reading == null)) {
      _unavailable = reading == null;
      notifyListeners();
    }
  }

  bool get _follows =>
      _settings.daylight && !(_settings.place?.pinned ?? false);
}
