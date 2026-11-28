// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Types a lower-case letter, or ? with Shift on a US layout.
Future<void> _type(WidgetTester tester, String character) async {
  if (character == '?') {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash, character: '?');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  } else {
    await tester.sendKeyEvent(
      LogicalKeyboardKey(character.codeUnitAt(0)),
      character: character,
    );
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Page Down and Page Up page by the view\'s own period', (
    tester,
  ) async {
    await pumpApp(tester);
    await _press(tester, LogicalKeyboardKey.pageDown);
    expect(find.text('March 2026 · Week 12'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.pageUp);
    await _press(tester, LogicalKeyboardKey.pageUp);
    expect(find.text('March 2026 · Week 10'), findsOneWidget);

    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.pageDown);
    expect(find.text('April 2026'), findsOneWidget);
  });

  testWidgets('Home and T go to today', (tester) async {
    await pumpApp(tester);
    await _press(tester, LogicalKeyboardKey.pageDown);
    await _press(tester, LogicalKeyboardKey.home);
    expect(find.text('March 2026 · Week 11'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.pageDown);
    await _type(tester, 't');
    expect(find.text('March 2026 · Week 11'), findsOneWidget);
  });

  testWidgets('D, W, M and A switch the view and N opens a new event', (
    tester,
  ) async {
    await pumpApp(tester);
    await _type(tester, 'm');
    expect(find.text('March 2026'), findsOneWidget);
    await _type(tester, 'a');
    expect(find.text('From Wed 11 Mar 2026'), findsOneWidget);
    await _type(tester, 'd');
    expect(find.text('Wed 11 Mar 2026'), findsOneWidget);
    await _type(tester, 'w');
    expect(find.text('March 2026 · Week 11'), findsOneWidget);
    await _type(tester, 'n');
    expect(find.widgetWithText(TextField, 'Start (UTC)'), findsOneWidget);
  });

  testWidgets('in German, H goes to today and T shows the day', (tester) async {
    await pumpApp(tester, locale: const Locale('de'));
    await _press(tester, LogicalKeyboardKey.pageDown);
    await _type(tester, 'h');
    expect(find.text('März 2026 · KW 11'), findsOneWidget);
    await _type(tester, 't');
    expect(find.text('Mi 11. Mär 2026'), findsOneWidget);
  });

  testWidgets('typing in the editor never reaches the calendar behind it', (
    tester,
  ) async {
    await pumpApp(tester);
    await _type(tester, 'n');
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Demo');
    await _type(tester, 'm');
    await _press(tester, LogicalKeyboardKey.pageDown);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.text('March 2026 · Week 11'), findsOneWidget);
  });

  testWidgets('? lists every shortcut', (tester) async {
    await pumpApp(tester);
    await _type(tester, '?');
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
    for (final key in ['Page Up', 'Page Down', 'Home', 'T', 'D', 'W', 'M']) {
      expect(find.text(key), findsOneWidget, reason: key);
    }
    expect(find.text('Ctrl+S'), findsOneWidget);
    expect(find.text('Esc'), findsOneWidget);
  });

  testWidgets('tooltips name each key', (tester) async {
    await pumpApp(tester);
    for (final tip in [
      'Previous (Page Up)',
      'Next (Page Down)',
      'Today (T)',
      'Day (D)',
      'Week (W)',
      'Month (M)',
      'Agenda (A)',
      'New event (N)',
    ]) {
      expect(find.byTooltip(tip), findsOneWidget, reason: tip);
    }
  });

  testWidgets('Ctrl+S saves the event and Esc closes the editor', (
    tester,
  ) async {
    await pumpApp(tester);
    await _type(tester, 'n');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await _press(tester, LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(
      find.widgetWithText(TextField, 'Title'),
      findsOneWidget,
      reason: 'an event without a title cannot be saved',
    );

    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Keyed');
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await _press(tester, LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Title'), findsNothing);
    expect(find.text('Keyed'), findsOneWidget);

    await _type(tester, 'n');
    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.widgetWithText(TextField, 'Title'), findsNothing);
  });
}
