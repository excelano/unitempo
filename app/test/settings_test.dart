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
}
