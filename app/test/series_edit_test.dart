// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo/ui/editor/event_editor_page.dart';
import 'package:unitempo_core/unitempo_core.dart';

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

  testWidgets('Edit series that cannot be read says so and opens nothing', (
    tester,
  ) async {
    final account = _Account(
      SeriesRule(
        startUtc: DateTime.utc(2026, 3, 10, 16),
        endUtc: DateTime.utc(2026, 3, 10, 17),
        recurrence: null,
      ),
    )..unreadable = true;
    await pumpApp(tester, store: CalendarStore([account]));
    await tester.tap(find.text('Plan').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit series'));
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorPage), findsNothing);
    expect(find.textContaining('Service Unavailable'), findsOneWidget);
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

  testWidgets('a new event moved twice repeats only on the day it ends up '
      'on', (tester) async {
    await pumpApp(tester);
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(
          MaterialPageRoute<bool>(
            builder: (_) =>
                EventEditorPage(start: DateTime.utc(2027, 3, 1, 15)),
          ),
        );
    await tester.pumpAndSettle();
    final start = find.widgetWithText(TextField, 'Start (UTC)');
    for (final day in ['02', '03']) {
      await tester.enterText(start, '2027-03-${day}T15:00Z');
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Does not repeat').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weekly').last);
    await tester.pumpAndSettle();
    expect(_selectedDays(tester), {'Wed'});
  });

  group('the series editor', () {
    final weekly = UtcRecurrence(
      frequency: RecurrenceFrequency.weekly,
      interval: 2,
      weekdays: {DateTime.tuesday, DateTime.thursday},
      count: 6,
    );

    testWidgets('fills the repeat fields and the start from the series', (
      tester,
    ) async {
      await _openSeries(
        tester,
        _Account(
          SeriesRule(
            startUtc: DateTime.utc(2026, 12, 15, 16),
            endUtc: DateTime.utc(2026, 12, 15, 17),
            recurrence: weekly,
          ),
        ),
      );
      expect(find.text('Edit series'), findsOneWidget);
      expect(find.text('Weekly'), findsOneWidget);
      expect(_field(tester, 'Start (UTC)'), '2026-12-15T16:00Z');
      expect(find.text('60 min'), findsOneWidget);
      expect(_selectedDays(tester), {'Tue', 'Thu'});
      expect(find.widgetWithText(TextField, '2'), findsOneWidget);
      expect(find.widgetWithText(TextField, '6'), findsOneWidget);
    });

    testWidgets('holds a zoned series at the opened occurrence\'s UTC time '
        'on its first date', (tester) async {
      await _openSeries(
        tester,
        _Account(
          SeriesRule(
            startUtc: DateTime.utc(2026, 7, 6, 14),
            endUtc: DateTime.utc(2026, 7, 6, 15),
            recurrence: UtcRecurrence(
              frequency: RecurrenceFrequency.weekly,
              weekdays: {DateTime.monday},
            ),
            zone: 'America/Chicago',
          ),
        ),
        occurrenceStart: DateTime.utc(2026, 12, 14, 15),
      );
      expect(_field(tester, 'Start (UTC)'), '2026-07-06T15:00Z');
    });

    testWidgets('saves a title change as content and a time change as a '
        'retime with the rule', (tester) async {
      final account = _Account(
        SeriesRule(
          startUtc: DateTime.utc(2026, 12, 15, 16),
          endUtc: DateTime.utc(2026, 12, 15, 17),
          recurrence: weekly,
        ),
      );
      await _openSeries(tester, account);
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Plan B');
      await _save(tester);
      expect(account.updated.single.retimed, isFalse);
      expect(account.updated.single.content.title, 'Plan B');

      await _openSeries(tester, account, pumped: true);
      await tester.enterText(
        find.widgetWithText(TextField, 'Start (UTC)'),
        '2026-12-15T18:00Z',
      );
      await _save(tester);
      final edit = account.updated.last;
      expect(edit.retimed, isTrue);
      expect(edit.content.startUtc, DateTime.utc(2026, 12, 15, 18));
      expect(edit.recurrence!.toRrule(), weekly.toRrule());
    });

    testWidgets('says a time change fixes a zoned series in UTC, and a title '
        'change does not', (tester) async {
      await _openSeries(
        tester,
        _Account(
          SeriesRule(
            startUtc: DateTime.utc(2026, 12, 15, 16),
            endUtc: DateTime.utc(2026, 12, 15, 17),
            recurrence: UtcRecurrence(
              frequency: RecurrenceFrequency.weekly,
              weekdays: {DateTime.tuesday},
            ),
            zone: 'America/Chicago',
          ),
        ),
      );
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Plan B');
      await tester.pumpAndSettle();
      expect(find.textContaining('fixes this series in UTC'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextField, 'Start (UTC)'),
        '2026-12-15T17:00Z',
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Saving fixes this series in UTC. In America/Chicago it will show '
          'at 12:00 instead of 11:00 from Tue 16 Mar 2027.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('locks the time of a zoned series with a rule it cannot '
        'write', (tester) async {
      await _openSeries(
        tester,
        _Account(
          SeriesRule(
            startUtc: DateTime.utc(2026, 12, 15, 16),
            endUtc: DateTime.utc(2026, 12, 15, 17),
            recurrence: null,
            zone: 'America/Chicago',
          ),
        ),
      );
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Start (UTC)'))
            .enabled,
        isFalse,
      );
      expect(_button(tester, Icons.event), isNull);
      expect(_button(tester, Icons.schedule), isNull);
      expect(
        tester
            .widget<DropdownButtonFormField<int>>(
              find.byType(DropdownButtonFormField<int>),
            )
            .onChanged,
        isNull,
      );
      expect(
        find.text(
          "This series follows America/Chicago. Its time can't be changed "
          'here.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('rule set in another app'), findsOneWidget);
    });

    testWidgets('lets the time of day of a UTC series with a rule it cannot '
        'write change, not its date', (tester) async {
      await _openSeries(
        tester,
        _Account(
          SeriesRule(
            startUtc: DateTime.utc(2026, 12, 15, 16),
            endUtc: DateTime.utc(2026, 12, 15, 17),
            recurrence: null,
          ),
        ),
      );
      expect(_button(tester, Icons.event), isNull);
      expect(_button(tester, Icons.schedule), isNotNull);
      expect(
        tester
            .widget<DropdownButtonFormField<int>>(
              find.byType(DropdownButtonFormField<int>),
            )
            .onChanged,
        isNotNull,
      );
      expect(find.text('Repeat'), findsNothing);
      expect(
        find.text(
          "Repeats by a rule set in another app. Its days can't be changed "
          'here.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('starts on the first date of the new weekdays', (tester) async {
      final account = _Account(
        SeriesRule(
          startUtc: DateTime.utc(2026, 12, 15, 16),
          endUtc: DateTime.utc(2026, 12, 15, 17),
          recurrence: UtcRecurrence(
            frequency: RecurrenceFrequency.weekly,
            weekdays: {DateTime.tuesday},
          ),
        ),
      );
      await _openSeries(tester, account);
      await tester.tap(find.widgetWithText(FilterChip, 'Tue'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Thu'));
      await tester.pumpAndSettle();
      await _save(tester);
      final edit = account.updated.single;
      expect(edit.content.startUtc, DateTime.utc(2026, 12, 17, 16));
      expect(edit.recurrence!.weekdays, {DateTime.thursday});
    });

    testWidgets('a start moved to another day takes its weekday along', (
      tester,
    ) async {
      final account = _Account(
        SeriesRule(
          startUtc: DateTime.utc(2026, 12, 14, 16),
          endUtc: DateTime.utc(2026, 12, 14, 17),
          recurrence: UtcRecurrence(
            frequency: RecurrenceFrequency.weekly,
            weekdays: {DateTime.monday, DateTime.wednesday},
          ),
        ),
      );
      await _openSeries(tester, account);
      final start = find.widgetWithText(TextField, 'Start (UTC)');
      await tester.enterText(start, '2026-12-16T16:00Z');
      await tester.pumpAndSettle();
      expect(_selectedDays(tester), {'Wed'});
      await tester.enterText(start, '2026-12-15T16:00Z');
      await tester.pumpAndSettle();
      expect(_selectedDays(tester), {'Tue', 'Wed'});
      await _save(tester);
      expect(account.updated.single.recurrence!.weekdays, {
        DateTime.tuesday,
        DateTime.wednesday,
      });
    });

    testWidgets('names the local date a zoned series moves on', (tester) async {
      await _openSeries(
        tester,
        _Account(
          SeriesRule(
            startUtc: DateTime.utc(2026, 12, 15, 2),
            endUtc: DateTime.utc(2026, 12, 15, 3),
            recurrence: UtcRecurrence(
              frequency: RecurrenceFrequency.weekly,
              weekdays: {DateTime.tuesday},
            ),
            zone: 'America/Chicago',
          ),
        ),
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Start (UTC)'),
        '2026-12-15T03:00Z',
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Saving fixes this series in UTC. In America/Chicago it will show '
          'at 22:00 instead of 21:00 from Mon 15 Mar 2027.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('From Mon 15 Mar 2027, this shows as 22:00 CDT'),
        findsOneWidget,
      );
    });

    testWidgets('previews the update with the cancellations sent again and '
        'says changed occurrences go back', (tester) async {
      final account = _Account(
        SeriesRule(
          startUtc: DateTime.utc(2026, 12, 15, 16),
          endUtc: DateTime.utc(2026, 12, 15, 17),
          recurrence: UtcRecurrence(
            frequency: RecurrenceFrequency.weekly,
            weekdays: {DateTime.tuesday},
          ),
          cancelled: {DateTime.utc(2026, 12, 22, 16)},
          changed: {DateTime.utc(2026, 12, 29, 16)},
        ),
        attendees: ['maria@example.com'],
      );
      await _openSeries(tester, account);
      expect(find.textContaining('goes back to the series'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextField, 'Start (UTC)'),
        '2026-12-15T17:00Z',
      );
      await tester.pumpAndSettle();
      expect(
        find.text('1 occurrence changed on its own goes back to the series.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Preview and send'));
      await tester.pumpAndSettle();
      expect(find.text('Send this update?'), findsOneWidget);
      expect(
        find.text(
          'Attendees also get the cancellation of 1 occurrence cancelled '
          'earlier.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('instead of'), findsWidgets);
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(account.updated.single.retimed, isTrue);
      expect(account.cancelled, [DateTime.utc(2026, 12, 22, 17)]);
    });
  });
}

String _field(WidgetTester tester, String label) => tester
    .widget<TextField>(find.widgetWithText(TextField, label))
    .controller!
    .text;

Set<String> _selectedDays(WidgetTester tester) => {
  for (final chip in tester.widgetList<FilterChip>(find.byType(FilterChip)))
    if (chip.selected) (chip.label as Text).data!,
};

VoidCallback? _button(WidgetTester tester, IconData icon) => tester
    .widget<IconButton>(find.widgetWithIcon(IconButton, icon).first)
    .onPressed;

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
}

Future<void> _openSeries(
  WidgetTester tester,
  _Account account, {
  DateTime? occurrenceStart,
  bool pumped = false,
}) async {
  if (!pumped) await pumpApp(tester, store: CalendarStore([account]));
  final start =
      occurrenceStart ?? account.rule.startUtc.add(const Duration(days: 14));
  final occurrence = CalendarEvent(
    providerId: 'plan@$start',
    accountId: 'me',
    calendarId: 'work',
    seriesId: 'plan',
    title: account.master.title,
    startUtc: start,
    endUtc: start.add(account.master.duration),
    userIsOrganizer: true,
    attendees: account.master.attendees,
  );
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .push(
        MaterialPageRoute<bool>(
          builder: (_) => EventEditorPage(
            start: account.rule.startUtc,
            editing: account.master,
            occurrence: occurrence,
            series: account.rule,
          ),
        ),
      );
  await tester.pumpAndSettle();
}

/// An account holding one series the user organizes, recording what it is
/// asked to change.
class _Account implements CalendarProvider, EditsSeries {
  _Account(this.rule, {List<String> attendees = const []})
    : master = CalendarEvent(
        providerId: 'plan',
        accountId: 'me',
        calendarId: 'work',
        title: 'Plan',
        startUtc: rule.startUtc,
        endUtc: rule.endUtc,
        userIsOrganizer: true,
        attendees: [
          for (final email in attendees)
            Attendee(email: email, status: AttendeeStatus.accepted),
        ],
      );

  final SeriesRule rule;
  final CalendarEvent master;
  final updated = <SeriesEdit>[];
  final cancelled = <DateTime>[];
  var unreadable = false;

  @override
  String get accountId => 'me';

  @override
  Future<List<Calendar>> listCalendars() async => [
    Calendar(id: 'work', accountId: 'me', name: 'Work', writable: true),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(
    DateTime fromUtc,
    DateTime toUtc,
  ) async => [
    for (final start in [
      rule.startUtc,
      rule.startUtc.add(const Duration(days: 7)),
    ])
      if (start.isBefore(toUtc) && !start.isBefore(fromUtc)) _occurrence(start),
  ];

  CalendarEvent _occurrence(DateTime start) => CalendarEvent(
    providerId: 'plan@$start',
    accountId: 'me',
    calendarId: 'work',
    seriesId: 'plan',
    title: master.title,
    startUtc: start,
    endUtc: start.add(master.duration),
    userIsOrganizer: true,
  );

  @override
  Future<CalendarEvent> getEvent(String id) async => id == 'plan'
      ? master
      : _occurrence(DateTime.parse(id.substring('plan@'.length)));

  @override
  Future<SeriesRule> seriesRule(String seriesId, {DateTime? atUtc}) async {
    if (unreadable) throw const ProviderException(503, 'Service Unavailable');
    return rule;
  }

  @override
  Future<CalendarEvent> updateSeries(String seriesId, SeriesEdit edit) async {
    updated.add(edit);
    return master;
  }

  @override
  Future<void> cancelOccurrence(
    String seriesId,
    DateTime occurrenceStartUtc,
  ) async {
    cancelled.add(occurrenceStartUtc);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
