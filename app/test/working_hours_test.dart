// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/state/settings.dart';
import 'package:unitempo/ui/views/working_hours.dart';

import 'harness.dart';

final _painted = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is WorkingHoursPainter,
);

void main() {
  test('their hours in pixels from the start of the day shown', () {
    expect(
      workingHoursMarks(
        'Europe/Berlin',
        DateTime.utc(2026, 11, 25),
        DateTime.utc(2026, 11, 26),
        60,
        startMinute: 9 * 60,
        endMinute: 17 * 60,
      ),
      [(480.0, 960.0)],
    );
  });

  testWidgets('the grid shades their hours only when on with a zone', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(_painted, findsNothing);
    await pumpApp(tester, settings: Settings()..workingZone = 'Europe/Berlin');
    expect(_painted, findsNothing);
    await pumpApp(tester, settings: Settings()..workingHours = true);
    expect(_painted, findsNothing);
    await pumpApp(
      tester,
      settings: Settings()
        ..workingHours = true
        ..workingZone = 'Europe/Berlin',
    );
    expect(_painted, findsWidgets);
  });

  testWidgets('the zone and hours are set in the settings', (tester) async {
    final scope = await pumpApp(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Working hours'),
      200,
      scrollable: scrollable,
    );
    await tester.tap(find.text('Working hours'));
    await tester.pumpAndSettle();
    expect(scope.settings.workingHours, isTrue);
    expect(
      find.text('Pick a time zone to shade its working hours'),
      findsOneWidget,
    );

    final field = find.widgetWithText(TextField, 'City or time zone');
    await tester.scrollUntilVisible(field, 200, scrollable: scrollable);
    await tester.enterText(field, 'Berlin');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Berlin · Europe/Berlin'));
    await tester.pumpAndSettle();
    expect(scope.settings.workingZone, 'Europe/Berlin');
    expect(scope.settings.recentZones, ['Europe/Berlin']);
    expect(field, findsNothing);

    await tester.tap(find.text('From 09:00'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Switch to text input mode'));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '8');
    await tester.enterText(fields.at(1), '30');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(scope.settings.workStart, 8 * 60 + 30);
    expect(find.text('From 08:30'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear Berlin'));
    await tester.pumpAndSettle();
    expect(scope.settings.workingZone, isNull);
    expect(field, findsOneWidget);
  });

  testWidgets("this device's own zone is offered for working hours", (
    tester,
  ) async {
    final scope = await pumpApp(
      tester,
      settings: Settings()..workingHours = true,
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final own = find.widgetWithText(ActionChip, 'Chicago');
    await tester.scrollUntilVisible(
      own,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(own);
    await tester.pumpAndSettle();
    expect(scope.settings.workingZone, 'America/Chicago');
    expect(scope.settings.recentZones, isEmpty);
  });
}
