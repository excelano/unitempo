// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/app.dart';
import 'package:unitempo/state/settings.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'harness.dart';

Future<void> _add(AppScope scope, String title, DateTime start) =>
    scope.store.create(
      NewEvent(
        calendarId: 'personal',
        content: EventContent(
          title: title,
          startUtc: start,
          endUtc: start.add(const Duration(hours: 1)),
        ),
      ),
    );

void main() {
  testWidgets('without weekends the week view shows Monday to Friday', (
    tester,
  ) async {
    await pumpApp(tester, settings: Settings()..showWeekends = false);
    for (final day in ['Mon 9', 'Tue 10', 'Wed 11', 'Thu 12', 'Fri 13']) {
      expect(find.text(day), findsOneWidget, reason: day);
    }
    expect(find.text('Sun 8'), findsNothing);
    expect(find.text('Sat 14'), findsNothing);
    expect(find.text('March 2026 · Week 11'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(find.text('Mon 16'), findsOneWidget);
    expect(find.text('Sun 15'), findsNothing);
    expect(find.text('March 2026 · Week 12'), findsOneWidget);
  });

  testWidgets('the day view still shows a weekend day', (tester) async {
    await pumpApp(tester, settings: Settings()..showWeekends = false);
    await tester.tap(find.text('Fri 13'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(find.text('Sat 14 Mar 2026'), findsOneWidget);
  });

  testWidgets('a hidden weekend day with events is marked, and opens', (
    tester,
  ) async {
    final scope = await pumpApp(
      tester,
      settings: Settings()..showWeekends = false,
    );
    expect(find.textContaining('+'), findsNothing);
    await _add(scope, 'Hike', DateTime.utc(2026, 3, 14, 10));
    await _add(scope, 'Market', DateTime.utc(2026, 3, 14, 14));
    await _add(scope, 'Brunch', DateTime.utc(2026, 3, 8, 11));
    await tester.pumpAndSettle();

    final saturday = find.text('Sat +2');
    final sunday = find.text('Sun +1');
    expect(saturday, findsOneWidget);
    expect(sunday, findsOneWidget);
    expect(
      tester.getCenter(sunday).dx,
      lessThan(tester.getCenter(find.text('Mon 9')).dx),
      reason: 'Sunday comes before the shown days in a week from Sunday',
    );
    expect(
      tester.getCenter(saturday).dx,
      greaterThan(tester.getCenter(find.text('Thu 12')).dx),
    );
    expect(find.byTooltip('2 events on Sat 14'), findsOneWidget);

    await tester.tap(saturday);
    await tester.pumpAndSettle();
    expect(find.text('Sat 14 Mar 2026'), findsOneWidget);
    expect(find.text('Hike'), findsOneWidget);
  });

  testWidgets('in a week from Monday both weekend days come after Friday', (
    tester,
  ) async {
    final scope = await pumpApp(
      tester,
      settings: Settings()
        ..showWeekends = false
        ..firstDayOfWeek = DateTime.monday,
    );
    await _add(scope, 'Hike', DateTime.utc(2026, 3, 14, 10));
    await _add(scope, 'Brunch', DateTime.utc(2026, 3, 15, 11));
    await tester.pumpAndSettle();
    final thursday = tester.getCenter(find.text('Thu 12')).dx;
    final saturday = tester.getCenter(find.text('Sat +1')).dx;
    expect(saturday, greaterThan(thursday));
    expect(tester.getCenter(find.text('Sun +1')).dx, greaterThan(saturday));
  });

  testWidgets('weekends are shown by default and switched off in Settings', (
    tester,
  ) async {
    final scope = await pumpApp(tester);
    expect(find.text('Sat 14'), findsOneWidget);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final toggle = find.widgetWithText(
      SwitchListTile,
      'Show weekends in the week view',
    );
    await tester.scrollUntilVisible(toggle, 100);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(scope.settings.showWeekends, isFalse);
  });
}
