// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

import 'settings.dart';

typedef ReadLocation =
    Future<({double latitude, double longitude})?> Function();

/// The device's position, or null when it is off, refused or takes longer
/// than ten seconds. GeoClue without a source never answers, and
/// geolocator's own time limit does not end that wait on Linux.
Future<({double latitude, double longitude})?> readDeviceLocation() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.low),
    ).timeout(const Duration(seconds: 10));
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

  /// Whether the last reading gave no location.
  bool get unavailable => _unavailable;

  Future<void> refresh() async {
    if (!_follows) return;
    final reading = await _read();
    if (!_follows) return;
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
