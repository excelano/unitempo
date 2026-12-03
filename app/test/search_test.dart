// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo/ui/home_page.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'harness.dart';

CalendarEvent _event(String account, String title, DateTime start) =>
    CalendarEvent(
      providerId: '$account/$title',
      accountId: account,
      calendarId: account,
      title: title,
      startUtc: start,
      endUtc: start.add(const Duration(hours: 1)),
      userIsOrganizer: true,
    );

/// An account holding [events], recording the ranges it was asked for.
class _Listing implements CalendarProvider {
  _Listing(this.accountId, this.events, {this.fails = false});

  @override
  final String accountId;
  final List<CalendarEvent> events;
  final bool fails;
  final asked = <(DateTime, DateTime)>[];

  /// Holds every read until it completes, once set.
  Completer<void>? gate;

  @override
  Future<List<Calendar>> listCalendars() async => [
    Calendar(
      id: accountId,
      accountId: accountId,
      name: accountId,
      writable: true,
    ),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(DateTime from, DateTime to) async {
    asked.add((from, to));
    await gate?.future;
    if (fails) throw const ProviderException(500, 'down');
    return [
      for (final e in events)
        if (e.endUtc.isAfter(from) && e.startUtc.isBefore(to)) e,
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final now = DateTime.utc(2026, 11, 27, 12);

  test('finds titles in every account a year either side of now, soonest '
      'first, whatever the case', () async {
    final google = _Listing('g', [
      _event('g', 'Roadmap review', now.add(const Duration(days: 30))),
      _event('g', 'Lunch', now.add(const Duration(days: 2))),
    ]);
    final outlook = _Listing('o', [
      _event('o', 'Quarterly REVIEW', now.subtract(const Duration(days: 300))),
      _event('o', 'Old review', now.subtract(const Duration(days: 400))),
    ]);
    final store = CalendarStore([google, outlook]);
    final found = await store.search('review', around: now);
    expect(
      [for (final e in found.events) e.title],
      ['Quarterly REVIEW', 'Roadmap review'],
    );
    expect(found.failed, isEmpty);
    expect(outlook.asked.last, (
      now.subtract(const Duration(days: 365)),
      now.add(const Duration(days: 365)),
    ));
  });

  test('an account that cannot be searched is named, and the rest are '
      'found', () async {
    final store = CalendarStore([
      _Listing('o', [_event('o', 'Review', now)], fails: true),
      _Listing('p', [_event('p', 'Review', now)]),
    ]);
    final found = await store.search('review', around: now);
    expect([for (final e in found.events) e.accountId], ['p']);
    expect(found.failed, ['o']);
  });

  testWidgets('a result opens its day', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Search (Ctrl+F)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'review');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Roadmap review'), findsOneWidget);
    expect(find.text('Quarterly review'), findsOneWidget);
    await tester.tap(find.text('Roadmap review'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SegmentedButton<CalendarView>>(
            find.byType(SegmentedButton<CalendarView>),
          )
          .selected,
      {CalendarView.day},
    );
    expect(find.text('Roadmap review'), findsOneWidget);
  });

  testWidgets('a search that takes a while says Searching until its results '
      'come', (tester) async {
    final listing = _Listing('g', [
      _event('g', 'Roadmap review', DateTime.utc(2026, 3, 12, 15)),
    ]);
    await pumpApp(tester, store: CalendarStore([listing]));
    await tester.tap(find.byTooltip('Search (Ctrl+F)'));
    await tester.pumpAndSettle();
    listing.gate = Completer<void>();
    await tester.enterText(find.byType(TextField), 'review');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(find.text('Searching…'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Searching…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    listing.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Searching…'), findsNothing);
    expect(find.text('Roadmap review'), findsOneWidget);
  });
}
