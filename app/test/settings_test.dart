// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/state/settings.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  test('settings are kept on the device and read back', () async {
    final kept = MemorySettingsStore();
    final settings = Settings(kept: kept);
    await settings.load();
    expect(settings.firstDayOfWeek, isNull);
    settings
      ..appLocale = const Locale('de')
      ..invitationLocale = TimeLocale.en
      ..courtesyLine = false
      ..firstDayOfWeek = DateTime.sunday
      ..showLocalTime = false
      ..localDays = false
      ..showWeekends = false
      ..daylight = true
      ..place = const Place(29.7604, -95.3698, pinned: true)
      ..hourHeight = 120
      ..showCalendar('me@example.com', 'family', false);
    await settings.saved;
    final again = Settings(kept: kept);
    await again.load();
    expect(again.appLocale, const Locale('de'));
    expect(again.invitationLocale, TimeLocale.en);
    expect(again.courtesyLine, isFalse);
    expect(again.firstDayOfWeek, DateTime.sunday);
    expect(again.showLocalTime, isFalse);
    expect(again.localDays, isFalse);
    expect(again.showWeekends, isFalse);
    expect(again.daylight, isTrue);
    expect(again.place, const Place(29.76, -95.37, pinned: true));
    expect(again.hourHeight, 120);
    expect(again.shows('me@example.com', 'family'), isFalse);
    expect(again.shows('me@example.com', 'work'), isTrue);
    expect(again.shows('other@example.com', 'family'), isTrue);
  });

  test('nothing kept yet gives the defaults', () async {
    final settings = Settings(kept: MemorySettingsStore());
    await settings.load();
    expect(settings.appLocale, isNull);
    expect(settings.courtesyLine, isTrue);
    expect(settings.showLocalTime, isTrue);
    expect(settings.localDays, isTrue);
    expect(settings.showWeekends, isTrue);
    expect(settings.daylight, isFalse);
    expect(settings.place, isNull);
    expect(settings.hourHeight, 60);
    expect(settings.shows('me@example.com', 'family'), isTrue);
  });

  test(
    'a calendar hidden and shown again is no longer kept as hidden',
    () async {
      final kept = MemorySettingsStore();
      final settings = Settings(kept: kept)
        ..showCalendar('me@example.com', 'family', false)
        ..showCalendar('me@example.com', 'family', true);
      await settings.saved;
      expect(kept.values['hiddenCalendars'], isEmpty);
    },
  );

  test('turning daylight off forgets the place', () async {
    final kept = MemorySettingsStore();
    final settings = Settings(kept: kept)
      ..daylight = true
      ..place = const Place(29.76, -95.37)
      ..daylight = false;
    await settings.saved;
    expect(settings.place, isNull);
    expect(kept.values.containsKey('place'), isFalse);
  });

  test('the last five zones used are kept, newest first', () async {
    final kept = MemorySettingsStore();
    final settings = Settings(kept: kept);
    for (final zone in [
      'Europe/Berlin',
      'Asia/Tokyo',
      'Asia/Kolkata',
      'America/New_York',
      'Europe/London',
      'Australia/Sydney',
      'Asia/Tokyo',
    ]) {
      settings.useZone(zone);
    }
    await settings.saved;
    final again = Settings(kept: kept);
    await again.load();
    expect(again.recentZones, [
      'Asia/Tokyo',
      'Australia/Sydney',
      'Europe/London',
      'America/New_York',
      'Asia/Kolkata',
    ]);
  });

  test('recent zones can be cleared', () async {
    final kept = MemorySettingsStore();
    final settings = Settings(kept: kept)
      ..useZone('Europe/Berlin')
      ..clearRecentZones();
    await settings.saved;
    expect(settings.recentZones, isEmpty);
    expect(kept.values['recentZones'], isEmpty);
  });

  test('their working hours are kept, 09:00 to 17:00 by default', () async {
    final kept = MemorySettingsStore();
    final settings = Settings(kept: kept);
    await settings.load();
    expect(settings.workingHours, isFalse);
    expect(settings.workingZone, isNull);
    expect(settings.workStart, 9 * 60);
    expect(settings.workEnd, 17 * 60);
    settings
      ..workingHours = true
      ..workingZone = 'Europe/Berlin'
      ..workStart = 8 * 60 + 30
      ..workEnd = 16 * 60;
    await settings.saved;
    final again = Settings(kept: kept);
    await again.load();
    expect(again.workingHours, isTrue);
    expect(again.workingZone, 'Europe/Berlin');
    expect(again.workStart, 8 * 60 + 30);
    expect(again.workEnd, 16 * 60);
  });
}
