// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// Where the preferences are kept between runs.
abstract interface class SettingsStore {
  Future<Map<String, Object?>> read();
  Future<void> write(Map<String, Object?> values);
}

/// A JSON file in the app's support folder.
class FileSettingsStore implements SettingsStore {
  Future<File> get _file async =>
      File('${(await getApplicationSupportDirectory()).path}/settings.json');

  @override
  Future<Map<String, Object?>> read() async {
    final file = await _file;
    if (!await file.exists()) return const {};
    return (jsonDecode(await file.readAsString()) as Map)
        .cast<String, Object?>();
  }

  @override
  Future<void> write(Map<String, Object?> values) async {
    final file = await _file;
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(values));
  }
}

class MemorySettingsStore implements SettingsStore {
  var values = <String, Object?>{};

  @override
  Future<Map<String, Object?>> read() async => values;

  @override
  Future<void> write(Map<String, Object?> values) async =>
      this.values = Map.of(values);
}

/// Where the user is, in degrees north and east, for the daylight guide.
/// A pinned place was entered by hand and is not replaced by the device's.
final class Place {
  const Place(this.latitude, this.longitude, {this.pinned = false});

  final double latitude, longitude;
  final bool pinned;

  @override
  bool operator ==(Object other) =>
      other is Place &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.pinned == pinned;

  @override
  int get hashCode => Object.hash(latitude, longitude, pinned);
}

/// User preferences, kept on the device.
class Settings extends ChangeNotifier {
  Settings({SettingsStore? kept}) : _kept = kept ?? MemorySettingsStore();

  final SettingsStore _kept;
  Locale? _appLocale;
  TimeLocale? _invitationLocale;
  bool _courtesyLine = true;
  int? _firstDayOfWeek;
  bool _showLocalTime = true;
  bool _localDays = true;
  bool _showWeekends = true;
  bool _daylight = false;
  Place? _place;
  List<String> _recentZones = [];
  bool _workingHours = false;
  String? _workingZone;
  int _workStart = 9 * 60;
  int _workEnd = 17 * 60;
  double _hourHeight = standardHourHeight;
  Set<String> _hiddenCalendars = {};
  Map<String, int> _calendarColors = {};

  /// Completes when the latest change is written.
  Future<void> saved = Future.value();

  Future<void> load() async {
    final values = await _kept.read();
    _appLocale = switch (values['appLocale']) {
      final String code => Locale(code),
      _ => null,
    };
    _invitationLocale = TimeLocale.values
        .where((t) => t.name == values['invitationLocale'])
        .firstOrNull;
    _courtesyLine = values['courtesyLine'] != false;
    _firstDayOfWeek = values['firstDayOfWeek'] as int?;
    _showLocalTime = values['showLocalTime'] != false;
    _localDays = values['localDays'] != false;
    _showWeekends = values['showWeekends'] != false;
    _daylight = values['daylight'] == true;
    _place = switch (values['place']) {
      {
        'latitude': final num latitude,
        'longitude': final num longitude,
        'pinned': final bool pinned,
      } =>
        Place(latitude.toDouble(), longitude.toDouble(), pinned: pinned),
      _ => null,
    };
    _recentZones = [
      ...((values['recentZones'] as List?) ?? const []).cast<String>(),
    ];
    _workingHours = values['workingHours'] == true;
    _workingZone = values['workingZone'] as String?;
    _workStart = values['workStart'] as int? ?? 9 * 60;
    _workEnd = values['workEnd'] as int? ?? 17 * 60;
    _hourHeight =
        (values['hourHeight'] as num?)?.toDouble() ?? standardHourHeight;
    _hiddenCalendars = {
      ...((values['hiddenCalendars'] as List?) ?? const []).cast<String>(),
    };
    _calendarColors = {
      ...((values['calendarColors'] as Map?) ?? const {}).cast<String, int>(),
    };
    notifyListeners();
  }

  /// Null follows the system language.
  Locale? get appLocale => _appLocale;
  set appLocale(Locale? value) => _set(() => _appLocale = value);

  /// Null follows the app language.
  TimeLocale? get invitationLocale => _invitationLocale;
  set invitationLocale(TimeLocale? value) =>
      _set(() => _invitationLocale = value);

  bool get courtesyLine => _courtesyLine;
  set courtesyLine(bool value) => _set(() => _courtesyLine = value);

  /// [DateTime.monday] or [DateTime.sunday]; null follows the language.
  int? get firstDayOfWeek => _firstDayOfWeek;
  set firstDayOfWeek(int? value) => _set(() => _firstDayOfWeek = value);

  /// Whether local times are shown beside UTC.
  bool get showLocalTime => _showLocalTime;
  set showLocalTime(bool value) => _set(() => _showLocalTime = value);

  /// Whether the views' days run from local midnight rather than 00:00 UTC.
  bool get localDays => _localDays;
  set localDays(bool value) => _set(() => _localDays = value);

  /// Whether the week view shows Saturday and Sunday.
  bool get showWeekends => _showWeekends;
  set showWeekends(bool value) => _set(() => _showWeekends = value);

  /// Whether the day and week views shade daylight at [place]. Turning it
  /// off forgets the place.
  bool get daylight => _daylight;
  set daylight(bool value) => _set(() {
    _daylight = value;
    if (!value) _place = null;
  });

  /// Kept to two decimals, about a kilometre.
  Place? get place => _place;
  set place(Place? value) => _set(
    () => _place = value == null
        ? null
        : Place(
            _rounded(value.latitude),
            _rounded(value.longitude),
            pinned: value.pinned,
          ),
  );

  static double _rounded(double degrees) => (degrees * 100).round() / 100;

  static const _recentZoneLimit = 5;

  /// The zones last picked in the editor or for working hours, newest first.
  List<String> get recentZones => List.unmodifiable(_recentZones);

  void useZone(String zone) => _set(
    () => _recentZones = [
      zone,
      ..._recentZones.where((z) => z != zone),
    ].take(_recentZoneLimit).toList(),
  );

  void clearRecentZones() => _set(() => _recentZones = []);

  /// Whether the day and week views shade [workingZone]'s working hours.
  bool get workingHours => _workingHours;
  set workingHours(bool value) => _set(() => _workingHours = value);

  /// The zone whose working hours are shaded.
  String? get workingZone => _workingZone;
  set workingZone(String? value) => _set(() => _workingZone = value);

  /// The working day's start and end on [workingZone]'s clock, in minutes
  /// past midnight. An end at or before the start runs past midnight.
  int get workStart => _workStart;
  set workStart(int value) => _set(() => _workStart = value);

  int get workEnd => _workEnd;
  set workEnd(int value) => _set(() => _workEnd = value);

  static const standardHourHeight = 60.0;

  /// How tall an hour is drawn in the day and week views, in logical
  /// pixels, as last pinched.
  double get hourHeight => _hourHeight;
  set hourHeight(double value) => _set(() => _hourHeight = value);

  /// Whether the views and the conflict check include a calendar.
  bool shows(String accountId, String calendarId) =>
      !_hiddenCalendars.contains(_calendarKey(accountId, calendarId));

  void showCalendar(String accountId, String calendarId, bool shown) => _set(
    () => shown
        ? _hiddenCalendars.remove(_calendarKey(accountId, calendarId))
        : _hiddenCalendars.add(_calendarKey(accountId, calendarId)),
  );

  /// The colour the user gave a calendar, as 0xAARRGGBB, or null to show
  /// its own.
  int? calendarColor(String accountId, String calendarId) =>
      _calendarColors[_calendarKey(accountId, calendarId)];

  void colorCalendar(String accountId, String calendarId, int? color) => _set(
    () => color == null
        ? _calendarColors.remove(_calendarKey(accountId, calendarId))
        : _calendarColors[_calendarKey(accountId, calendarId)] = color,
  );

  static String _calendarKey(String accountId, String calendarId) =>
      '$accountId $calendarId';

  void _set(VoidCallback change) {
    change();
    notifyListeners();
    saved = _kept.write({
      'appLocale': ?_appLocale?.languageCode,
      'invitationLocale': ?_invitationLocale?.name,
      'courtesyLine': _courtesyLine,
      'firstDayOfWeek': ?_firstDayOfWeek,
      'showLocalTime': _showLocalTime,
      'localDays': _localDays,
      'showWeekends': _showWeekends,
      'daylight': _daylight,
      if (_place case final place?)
        'place': {
          'latitude': place.latitude,
          'longitude': place.longitude,
          'pinned': place.pinned,
        },
      'recentZones': _recentZones,
      'workingHours': _workingHours,
      'workingZone': ?_workingZone,
      'workStart': _workStart,
      'workEnd': _workEnd,
      'hourHeight': _hourHeight,
      'hiddenCalendars': [..._hiddenCalendars]..sort(),
      'calendarColors': _calendarColors,
    });
  }
}
