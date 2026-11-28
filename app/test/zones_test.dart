// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

final _zoneField = find.widgetWithText(TextField, 'Their city or time zone');

Future<void> _newEventAt(WidgetTester tester, String start) async {
  await tester.tap(find.text('New event'));
  await tester.pumpAndSettle();
  await tester.enterText(find.widgetWithText(TextField, 'Start (UTC)'), start);
  await tester.pumpAndSettle();
}

/// Searches for [query] in the zone field and picks [option].
Future<void> _addZone(WidgetTester tester, String query, String option) async {
  await tester.ensureVisible(_zoneField);
  await tester.pumpAndSettle();
  await tester.enterText(_zoneField, query);
  await tester.pumpAndSettle();
  await tester.tap(find.text(option));
  await tester.pumpAndSettle();
}

void main() {
  group('their time', () {
    testWidgets('holds several zones, each cleared on its own', (tester) async {
      await pumpApp(tester);
      await _newEventAt(tester, '2026-11-27T15:00Z');
      await _addZone(tester, 'Berlin', 'Berlin · Europe/Berlin');
      await _addZone(tester, 'Tokyo', 'Tokyo · Asia/Tokyo');
      expect(find.byTooltip('Pick a time in Berlin'), findsOneWidget);
      expect(find.byTooltip('Pick a time in Tokyo'), findsOneWidget);
      expect(find.byTooltip('Clear Berlin'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear Berlin'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Pick a time in Berlin'), findsNothing);
      expect(find.byTooltip('Pick a time in Tokyo'), findsOneWidget);
    });

    testWidgets('takes three zones at most, and offers none picked already', (
      tester,
    ) async {
      await pumpApp(tester);
      await _newEventAt(tester, '2026-11-27T15:00Z');
      await _addZone(tester, 'Berlin', 'Berlin · Europe/Berlin');
      await tester.enterText(_zoneField, 'Berlin');
      await tester.pumpAndSettle();
      expect(find.text('Berlin · Europe/Berlin'), findsNothing);
      await tester.enterText(_zoneField, '');
      await _addZone(tester, 'Tokyo', 'Tokyo · Asia/Tokyo');
      await _addZone(tester, 'Kolkata', 'Kolkata · Asia/Kolkata');
      expect(_zoneField, findsNothing);
    });

    testWidgets('a series lists the daylight-saving dates of every zone', (
      tester,
    ) async {
      await pumpApp(tester);
      await _newEventAt(tester, '2026-03-16T15:00Z');
      await tester.tap(find.text('Does not repeat'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Weekly').last);
      await tester.pumpAndSettle();
      await _addZone(tester, 'Berlin', 'Berlin · Europe/Berlin');
      await _addZone(tester, 'Sydney', 'Sydney · Australia/Sydney');
      expect(find.textContaining('CST instead of'), findsOneWidget);
      expect(find.textContaining('CEST instead of'), findsOneWidget);
      expect(find.textContaining('AEDT instead of'), findsOneWidget);
    });

    testWidgets('three zones fit a phone', (tester) async {
      await pumpApp(tester, size: const Size(360, 800));
      await _newEventAt(tester, '2026-11-27T23:00Z');
      await _addZone(
        tester,
        'Port-au-Prince',
        'Port-au-Prince · America/Port-au-Prince',
      );
      await _addZone(tester, 'Kolkata', 'Kolkata · Asia/Kolkata');
      await _addZone(tester, 'Kathmandu', 'Kathmandu · Asia/Kathmandu');
      expect(tester.takeException(), isNull);
    });
  });

  group('recent zones', () {
    testWidgets('a zone picked once is offered before anything is typed', (
      tester,
    ) async {
      final scope = await pumpApp(tester);
      await _newEventAt(tester, '2026-11-27T15:00Z');
      expect(find.widgetWithText(ActionChip, 'Berlin'), findsNothing);
      await _addZone(tester, 'Berlin', 'Berlin · Europe/Berlin');
      expect(scope.settings.recentZones, ['Europe/Berlin']);
      expect(find.widgetWithText(ActionChip, 'Berlin'), findsNothing);
      await tester.tap(find.byTooltip('Clear Berlin'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ActionChip, 'Berlin'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Pick a time in Berlin'), findsOneWidget);
    });

    testWidgets('are cleared from the settings', (tester) async {
      final scope = await pumpApp(tester);
      scope.settings
        ..useZone('Asia/Tokyo')
        ..useZone('Europe/Berlin');
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Berlin, Tokyo'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(scope.settings.recentZones, isEmpty);
      expect(find.text('Berlin, Tokyo'), findsNothing);
    });
  });
}
