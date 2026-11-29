// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'l10n/app_localizations.dart';

/// The language this process's environment names in place of the
/// platform's.
final environmentLanguage = languageOverride(Platform.environment);

/// The language `POTEXT_LANG` in [environment] names, which takes the
/// platform's place as every app in the fleet does, or null when it names
/// none Unitempo has.
Locale? languageOverride(Map<String, String> environment) {
  final code = (environment['POTEXT_LANG'] ?? '').split(RegExp('[-_.]')).first;
  return AppLocalizations.supportedLocales
      .where((l) => l.languageCode == code)
      .firstOrNull;
}

/// The app's strings in [locale]'s language, or in English when Unitempo
/// lacks it.
AppLocalizations stringsFor(Locale locale) => lookupAppLocalizations(
  languageOverride({'POTEXT_LANG': locale.languageCode}) ?? const Locale('en'),
);

/// The weekday weeks start on by [material]'s reckoning.
int firstWeekdayOf(MaterialLocalizations material) =>
    switch (material.firstDayOfWeekIndex) {
      0 => DateTime.sunday,
      final index => index,
    };

/// The weekday weeks start on in [locale]'s language, or in English when
/// Unitempo lacks it, as the views find it.
Future<int> firstWeekdayFor(Locale locale) async => firstWeekdayOf(
  await GlobalMaterialLocalizations.delegate.load(
    Locale(stringsFor(locale).localeName),
  ),
);
