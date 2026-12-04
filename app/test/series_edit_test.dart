// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/ui/editor/event_editor_page.dart';

import 'harness.dart';

const _weekly = 'Weekly sync with Houston';

Future<void> _openWeekly(WidgetTester tester) async {
  await tester.tap(find.text(_weekly).first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an occurrence of a series the user organizes offers both '
      'edits', (tester) async {
    await pumpApp(tester);
    await _openWeekly(tester);
    expect(find.text('Edit this occurrence'), findsOneWidget);
    expect(find.text('Edit series'), findsOneWidget);
    expect(find.textContaining("can't be edited"), findsNothing);
  });

  testWidgets('Edit this occurrence changes that occurrence alone', (
    tester,
  ) async {
    final scope = await pumpApp(tester);
    await _openWeekly(tester);
    await tester.tap(find.text('Edit this occurrence'));
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorPage), findsOneWidget);
    expect(find.text('Repeat'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextField, 'Title'),
      'Weekly sync, this week only',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview and send'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    final found = await scope.store.search('Weekly sync', around: testNow);
    final titles = [for (final e in found.events) e.title];
    expect(
      titles.where((t) => t == 'Weekly sync, this week only'),
      hasLength(1),
    );
    expect(titles.where((t) => t == _weekly).length, greaterThan(10));
  });

  testWidgets('Edit series opens the editor on the whole series', (
    tester,
  ) async {
    await pumpApp(tester);
    await _openWeekly(tester);
    await tester.tap(find.text('Edit series'));
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorPage), findsOneWidget);
    expect(find.text('Repeat'), findsOneWidget);
  });

  testWidgets('a meeting someone else organizes offers neither', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Vendor demo').first);
    await tester.pumpAndSettle();
    expect(find.text('Edit this occurrence'), findsNothing);
    expect(find.text('Edit series'), findsNothing);
  });
}
