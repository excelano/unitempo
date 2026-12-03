// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

Future<void> _duplicate(WidgetTester tester, String title) async {
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Duplicate'));
  await tester.pumpAndSettle();
}

String _field(WidgetTester tester, String label) => tester
    .widget<TextField>(find.widgetWithText(TextField, label))
    .controller!
    .text;

void main() {
  testWidgets('a meeting you organize is copied with its attendees, and '
      'saving it sends a new invitation', (tester) async {
    await pumpApp(tester);
    await _duplicate(tester, 'Release window');
    expect(find.text('New event'), findsOneWidget);
    expect(_field(tester, 'Title'), 'Release window');
    expect(_field(tester, 'Start (UTC)'), '2026-03-11T18:00Z');
    expect(find.text('120 min'), findsOneWidget);
    expect(_field(tester, 'Attendees (optional)'), 'ops@example.com');
    expect(
      _field(tester, 'Notes (optional)'),
      'Freeze at 17:00 UTC. The rollback plan is in the runbook.',
    );
    expect(find.text('Does not repeat'), findsOneWidget);

    await tester.tap(find.text('Preview and send'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ops@example.com'), findsWidgets);
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Release window'), findsNWidgets(2));
  });

  testWidgets('an invitation you received is copied without its attendees', (
    tester,
  ) async {
    await pumpApp(tester);
    await _duplicate(tester, 'Vendor demo');
    expect(_field(tester, 'Title'), 'Vendor demo');
    expect(_field(tester, 'Location (optional)'), 'Room 4');
    expect(_field(tester, 'Attendees (optional)'), isEmpty);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('the copy keeps the calendar', (tester) async {
    await pumpApp(tester);
    await _duplicate(tester, 'Focus block');
    expect(find.text('Personal'), findsOneWidget);
    expect(find.text('Work'), findsNothing);
  });

  testWidgets('an occurrence of a series is copied as a single event', (
    tester,
  ) async {
    final scope = await pumpApp(tester);
    await _duplicate(tester, 'Weekly sync with Houston');
    expect(_field(tester, 'Title'), 'Weekly sync with Houston');
    expect(find.text('Does not repeat'), findsOneWidget);
    expect(find.text('45 min'), findsOneWidget);
    await tester.tap(find.text('Preview and send'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    final copies = scope.store.events.where(
      (e) => e.title == 'Weekly sync with Houston' && e.seriesId == null,
    );
    expect(copies, hasLength(1));
    expect(copies.single.startUtc, DateTime.utc(2026, 3, 9, 15));
    expect(
      copies.single.onlineMeetingUrl,
      'https://meet.example.com/weekly-sync',
    );
  });
}
