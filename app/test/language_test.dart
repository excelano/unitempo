// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/language.dart';

void main() {
  test('POTEXT_LANG names the language in place of the platform\'s', () {
    expect(languageOverride({'POTEXT_LANG': 'de'}), const Locale('de'));
    expect(
      languageOverride({'POTEXT_LANG': 'de_DE.UTF-8'}),
      const Locale('de'),
    );
    expect(languageOverride({'POTEXT_LANG': 'en-US'}), const Locale('en'));
  });

  test('without POTEXT_LANG, or naming a language Unitempo lacks, the '
      'platform decides', () {
    expect(languageOverride({}), isNull);
    expect(languageOverride({'POTEXT_LANG': ''}), isNull);
    expect(languageOverride({'POTEXT_LANG': 'fr'}), isNull);
  });

  test('the strings of a language Unitempo lacks are English', () {
    expect(stringsFor(const Locale('de', 'AT')).localeName, 'de');
    expect(stringsFor(const Locale('fr')).localeName, 'en');
  });

  test('weeks start on the day the language starts them on, as the views '
      'find it', () async {
    expect(await firstWeekdayFor(const Locale('en', 'US')), DateTime.sunday);
    expect(await firstWeekdayFor(const Locale('de', 'AT')), DateTime.monday);
    expect(await firstWeekdayFor(const Locale('fr')), DateTime.sunday);
  });
}
