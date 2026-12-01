// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo/ui/views/event_block.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'harness.dart';

class _Visit implements CalendarProvider {
  final visit = CalendarEvent(
    providerId: 'home/visit',
    accountId: 'me@example.com',
    calendarId: 'home',
    title: 'Office visit',
    startUtc: DateTime.utc(2026, 3, 11, 9, 30),
    endUtc: DateTime.utc(2026, 3, 11, 9, 40),
    userIsOrganizer: true,
  );

  @override
  String get accountId => 'me@example.com';

  @override
  Future<List<Calendar>> listCalendars() async => [
    Calendar(id: 'home', accountId: accountId, name: 'Home', writable: true),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(DateTime from, DateTime to) async => [
    visit,
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('an event shorter than its title is tall keeps the title '
      'whole inside its block', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(
      tester,
      size: const Size(393, 852),
      store: CalendarStore([_Visit()]),
    );
    await tester.tap(find.text('Day'));
    await tester.pumpAndSettle();
    final block = find.byType(EventBlock);
    final title = find.descendant(of: block, matching: find.byType(RichText));
    final paragraph = tester.renderObject<RenderParagraph>(title.first);
    expect(paragraph.text.toPlainText(), '09:30 Office visit');
    expect(
      paragraph.size.height,
      greaterThanOrEqualTo(
        paragraph.getMaxIntrinsicHeight(paragraph.size.width),
      ),
      reason: 'the title is cut off',
    );
    expect(
      tester.getRect(title.first).bottom,
      lessThanOrEqualTo(tester.getRect(block).bottom),
    );
  });
}
