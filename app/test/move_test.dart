// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'harness.dart';

final _start = DateTime.utc(2026, 12, 2, 15);

CalendarEvent _event(
  String account,
  String calendar, {
  String id = 'e1',
  String? seriesId,
  List<String> attendees = const [],
}) => CalendarEvent(
  providerId: '$calendar/$id',
  accountId: account,
  calendarId: calendar,
  title: 'Plan',
  startUtc: _start,
  endUtc: _start.add(const Duration(hours: 1)),
  seriesId: seriesId,
  userIsOrganizer: true,
  attendees: [
    for (final a in attendees)
      Attendee(email: a, status: AttendeeStatus.needsAction),
  ],
);

/// An account with [calendars], recording every write.
class _Account implements CalendarProvider {
  _Account(this.accountId, this.calendars, {this.events = const []});

  @override
  final String accountId;
  final List<String> calendars;
  final List<CalendarEvent> events;
  final writes = <String>[];

  @override
  Future<List<Calendar>> listCalendars() async => [
    for (final c in calendars)
      Calendar(id: c, accountId: accountId, name: c, writable: true),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(DateTime from, DateTime to) async => [
    for (final e in events)
      if (e.endUtc.isAfter(from) && e.startUtc.isBefore(to)) e,
  ];

  @override
  Future<CalendarEvent> createEvent(NewEvent event) async {
    writes.add('create ${event.calendarId} ${event.content.title}');
    return _event(accountId, event.calendarId, id: 'new');
  }

  @override
  Future<CalendarEvent> updateEvent(String id, EventContent content) async {
    writes.add('update $id ${content.title}');
    return _event(accountId, id.split('/').first);
  }

  @override
  Future<void> cancelEvent(String id) async => writes.add('cancel $id');

  @override
  Future<void> respond(String id, Response response) async {}

  @override
  Future<CalendarEvent> getEvent(String id) async =>
      events.where((e) => e.providerId == id || e.seriesId == id).firstOrNull ??
      _event(accountId, id.split('/').first);

  @override
  Future<void> cancelOccurrence(String seriesId, DateTime start) async {}
}

class _MovingAccount extends _Account implements MovesEvents {
  _MovingAccount(super.accountId, super.calendars, {super.events});

  @override
  Future<void> moveEvent(String id, String toCalendarId) async =>
      writes.add('move $id $toCalendarId');
}

void main() {
  late _MovingAccount google;
  late _Account outlook;
  late CalendarStore store;
  final renamed = EventContent(
    title: 'Plan v2',
    startUtc: _start,
    endUtc: _start.add(const Duration(hours: 1)),
  );

  setUp(() async {
    google = _MovingAccount('g', ['g-work', 'g-home']);
    outlook = _Account('o', ['o-work', 'o-home']);
    store = CalendarStore([google, outlook]);
    await store.reload();
  });

  test('within an account that moves events, the event is edited and moved '
      'as itself', () async {
    final event = _event('g', 'g-work');
    expect(store.movesAsItself(event, 'g-home'), isTrue);
    await store.move(event, 'g-home', renamed);
    expect(google.writes, [
      'update g-work/e1 Plan v2',
      'move g-work/e1 g-home',
    ]);
  });

  test('a whole series moves by its series id', () async {
    final occurrence = _event('g', 'g-work', seriesId: 'g-work/s1');
    expect(store.movesSeries(occurrence, 'g-home'), isTrue);
    await store.moveSeries(occurrence, 'g-home');
    expect(google.writes, ['move g-work/s1 g-home']);
  });

  test('where the service cannot move, the event is made in the other '
      'calendar before it is cancelled in its own', () async {
    final event = _event('o', 'o-work', attendees: ['ann@example.com']);
    expect(store.movesAsItself(event, 'o-home'), isFalse);
    await store.move(event, 'o-home', renamed);
    expect(outlook.writes, ['create o-home Plan v2', 'cancel o-work/e1']);
  });

  test('between accounts, the event is made in the other account and '
      'cancelled in its own', () async {
    final event = _event('g', 'g-work');
    expect(store.movesAsItself(event, 'o-home'), isFalse);
    expect(store.movesSeries(event, 'o-home'), isFalse);
    await store.move(event, 'o-home', renamed);
    expect(outlook.writes, ['create o-home Plan v2']);
    expect(google.writes, ['cancel g-work/e1']);
  });

  test('a series moves only within an account that moves events', () {
    final occurrence = _event('o', 'o-work', seriesId: 'o-work/s1');
    expect(store.movesSeries(occurrence, 'o-home'), isFalse);
  });

  group('in the editor', () {
    Future<void> editAndMove(
      WidgetTester tester,
      String title,
      String from,
      String to,
    ) async {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(from).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(to).last);
      await tester.pumpAndSettle();
    }

    testWidgets('a plain event moves to another calendar on save', (
      tester,
    ) async {
      final scope = await pumpApp(tester);
      await editAndMove(tester, 'Focus block', 'Personal', 'Work');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        scope.store.events
            .where((e) => e.title == 'Focus block')
            .map((e) => e.calendarId),
        ['work'],
      );
    });

    testWidgets('a meeting that cannot move as itself shows the new '
        'invitation and the cancellation first', (tester) async {
      final scope = await pumpApp(tester);
      await editAndMove(tester, 'Release window', 'Work', 'Personal');
      await tester.tap(find.text('Preview and send'));
      await tester.pumpAndSettle();
      expect(find.text('Move this meeting?'), findsOneWidget);
      expect(
        find.text(
          'The meeting cannot move to Personal as it is, so each attendee '
          'gets a new invitation from Personal and a cancellation of the '
          'meeting in Work.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(
        scope.store.events
            .where((e) => e.title == 'Release window')
            .map((e) => e.calendarId),
        ['personal'],
      );
    });
  });

  group('a whole series', () {
    CalendarEvent occurrence(String account) => CalendarEvent(
      providerId: '$account-work/s1@1',
      accountId: account,
      calendarId: '$account-work',
      title: 'Standup',
      startUtc: testNow,
      endUtc: testNow.add(const Duration(hours: 1)),
      seriesId: '$account-work/s1',
      userIsOrganizer: true,
    );

    testWidgets('moves from the event page where its service moves events', (
      tester,
    ) async {
      final google = _MovingAccount(
        'g',
        ['g-work', 'g-home'],
        events: [occurrence('g')],
      );
      await pumpApp(tester, store: CalendarStore([google]));
      await tester.tap(find.text('Standup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move series'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('g-home'));
      await tester.pumpAndSettle();
      expect(google.writes, ['move g-work/s1 g-home']);
    });

    testWidgets('is not offered where its service cannot move it', (
      tester,
    ) async {
      final outlook = _Account(
        'o',
        ['o-work', 'o-home'],
        events: [occurrence('o')],
      );
      await pumpApp(tester, store: CalendarStore([outlook]));
      await tester.tap(find.text('Standup'));
      await tester.pumpAndSettle();
      expect(find.text('Move series'), findsNothing);
    });
  });

  group('a meeting that moves as itself', () {
    const update =
        'The meeting moves to g-home, which your calendar provider then names '
        'as its organizer, so each attendee gets this update to the same '
        'meeting.';

    testWidgets('previews the update from the editor', (tester) async {
      final google = _MovingAccount(
        'g',
        ['g-work', 'g-home'],
        events: [
          _event('g', 'g-work', attendees: ['ann@example.com']).copyWith(
            startUtc: testNow,
            endUtc: testNow.add(const Duration(hours: 1)),
          ),
        ],
      );
      await pumpApp(tester, store: CalendarStore([google]));
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('g-work').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('g-home').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview and send'));
      await tester.pumpAndSettle();
      expect(find.text('Send this update?'), findsOneWidget);
      expect(find.text(update), findsOneWidget);
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(google.writes.last, 'move g-work/e1 g-home');
    });

    testWidgets('previews the update before a series moves, and Back leaves '
        'it', (tester) async {
      final google = _MovingAccount(
        'g',
        ['g-work', 'g-home'],
        events: [
          CalendarEvent(
            providerId: 'g-work/s1@1',
            accountId: 'g',
            calendarId: 'g-work',
            title: 'Standup',
            startUtc: testNow,
            endUtc: testNow.add(const Duration(hours: 1)),
            seriesId: 'g-work/s1',
            userIsOrganizer: true,
            attendees: const [
              Attendee(
                email: 'ann@example.com',
                status: AttendeeStatus.accepted,
              ),
            ],
          ),
        ],
      );
      await pumpApp(tester, store: CalendarStore([google]));
      await tester.tap(find.text('Standup'));
      await tester.pumpAndSettle();
      Future<void> pick() async {
        await tester.tap(find.text('Move series'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('g-home'));
        await tester.pumpAndSettle();
      }

      await pick();
      expect(find.text(update), findsOneWidget);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(google.writes, isEmpty);

      await pick();
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(google.writes, ['move g-work/s1 g-home']);
    });
  });
}
