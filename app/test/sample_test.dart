// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/l10n/app_localizations.dart';
import 'package:unitempo/sample/sample_provider.dart';

void main() {
  final monday = DateTime.utc(2026, 3, 9);
  final saturday = DateTime.utc(2026, 3, 14);

  Future<List<(String, DateTime)>> week(DateTime now) async => [
    for (final e in await SampleProvider(now: now).listEvents(monday, saturday))
      (e.title, e.startUtc),
  ]..sort((a, b) => a.$2.compareTo(b.$2));

  test(
    'the sample week is the same whichever weekday it is opened on',
    () async {
      final fromMonday = await week(monday.add(const Duration(hours: 9)));
      for (var day = 1; day < 6; day++) {
        expect(
          await week(monday.add(Duration(days: day, hours: 9))),
          fromMonday,
        );
      }
    },
  );

  test('a week that starts on Sunday shows the same sample week, even when '
      'opened on its Sunday', () async {
    final fromMonday = await week(monday.add(const Duration(hours: 9)));
    final sunday = monday.subtract(const Duration(days: 1));
    for (var day = 0; day < 7; day++) {
      final sample = SampleProvider(
        now: sunday.add(Duration(days: day, hours: 9)),
        firstWeekday: DateTime.sunday,
      );
      final events = [
        for (final e in await sample.listEvents(monday, saturday))
          (e.title, e.startUtc),
      ]..sort((a, b) => a.$2.compareTo(b.$2));
      expect(events, fromMonday);
    }
  });

  test('every weekday has a meeting, most of them in the hours the Americas '
      'and Europe share', () async {
    final events = await week(monday.add(const Duration(hours: 9)));
    expect({for (final (_, start) in events) start.weekday}, {1, 2, 3, 4, 5});
    final shared = [
      for (final (_, start) in events)
        if (start.hour >= 13 && start.hour < 21) start,
    ];
    expect(shared.length, greaterThanOrEqualTo(events.length - 2));
  });

  test('the sample calendar speaks the language it is made in', () async {
    final sample = SampleProvider(
      now: monday,
      strings: lookupAppLocalizations(const Locale('de')),
    );
    expect(
      [for (final c in await sample.listCalendars()) c.name],
      ['Arbeit', 'Privat'],
    );
    final titles = {
      for (final e in await sample.listEvents(monday, saturday)) e.title,
    };
    expect(titles, contains('Mittagessen mit Lena'));
    expect(titles, isNot(contains('Lunch with Lena')));
  });
}
