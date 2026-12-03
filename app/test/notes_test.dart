// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'harness.dart';

const _releaseNotes =
    'Freeze at 17:00 UTC. The rollback plan is in the runbook.';

Finder _notes() => find.widgetWithText(TextField, 'Notes (optional)');

void main() {
  testWidgets('an event shows its notes', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Release window'));
    await tester.pumpAndSettle();
    expect(find.text(_releaseNotes), findsOneWidget);
  });

  testWidgets('notes typed in the editor are saved with the event', (
    tester,
  ) async {
    final scope = await pumpApp(tester);
    await tester.tap(find.text('New event'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Planning');
    await tester.enterText(
      find.widgetWithText(TextField, 'Start (UTC)'),
      '2026-03-12T09:00Z',
    );
    await tester.enterText(_notes(), 'Agenda:\n1. Numbers\n');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = scope.store.events.firstWhere((e) => e.title == 'Planning');
    expect(saved.notes, 'Agenda:\n1. Numbers');
  });

  testWidgets('an edit starts from the notes, and the preview shows them '
      'under the courtesy line', (tester) async {
    final scope = await pumpApp(tester);
    await tester.tap(find.text('Release window'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_notes()).controller!.text, _releaseNotes);
    await tester.enterText(_notes(), 'Freeze at 16:00 UTC.');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview and send'));
    await tester.pumpAndSettle();
    final event = scope.store.events.firstWhere(
      (e) => e.title == 'Release window',
    );
    expect(
      find.text('${courtesyLine(event.startUtc)}\n\nFreeze at 16:00 UTC.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(
      scope.store.events.firstWhere((e) => e.title == 'Release window').notes,
      'Freeze at 16:00 UTC.',
    );
  });

  testWidgets('an edit of notes with formatting says the formatting goes '
      'when they change', (tester) async {
    await pumpApp(tester);
    const warning =
        'This description has formatting Unitempo cannot keep. Changing the '
        'notes keeps the words but not the formatting.';
    await tester.tap(find.text('Focus block'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text(warning), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Release window'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text(warning), findsNothing);
  });
}
