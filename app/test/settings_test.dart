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
      ..showLocalTime = false;
    await settings.saved;
    final again = Settings(kept: kept);
    await again.load();
    expect(again.appLocale, const Locale('de'));
    expect(again.invitationLocale, TimeLocale.en);
    expect(again.courtesyLine, isFalse);
    expect(again.firstDayOfWeek, DateTime.sunday);
    expect(again.showLocalTime, isFalse);
  });

  test('nothing kept yet gives the defaults', () async {
    final settings = Settings(kept: MemorySettingsStore());
    await settings.load();
    expect(settings.appLocale, isNull);
    expect(settings.courtesyLine, isTrue);
    expect(settings.showLocalTime, isTrue);
  });
}
