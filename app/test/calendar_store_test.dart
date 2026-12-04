// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo/state/kept_list.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// An account whose answers are released by the test, one call at a time.
class GatedProvider implements CalendarProvider {
  GatedProvider(this.accountId);

  @override
  final String accountId;
  final calls = <(DateTime, DateTime, Completer<void>)>[];
  var calendarReads = 0;

  /// Answers the read of [from, to] still waiting, failing it with [error].
  void answer(DateTime from, DateTime to, {Object? error}) {
    final gate = calls
        .lastWhere((c) => c.$1 == from && c.$2 == to && !c.$3.isCompleted)
        .$3;
    error == null ? gate.complete() : gate.completeError(error);
  }

  /// The ranges asked for, as (first day, day after the last).
  List<(int, int)> get asked => [for (final c in calls) (c.$1.day, c.$2.day)];

  @override
  Future<List<Calendar>> listCalendars() async {
    calendarReads++;
    return _calendars();
  }

  List<Calendar> _calendars() => [
    Calendar(
      id: accountId,
      accountId: accountId,
      name: accountId,
      writable: true,
    ),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(
    DateTime fromUtc,
    DateTime toUtc,
  ) async {
    final gate = Completer<void>();
    calls.add((fromUtc, toUtc, gate));
    await gate.future;
    return [
      CalendarEvent(
        providerId: '$accountId/${fromUtc.day}-${toUtc.day}',
        accountId: accountId,
        calendarId: accountId,
        title: '$accountId ${fromUtc.day}-${toUtc.day}',
        startUtc: fromUtc,
        endUtc: fromUtc.add(const Duration(hours: 1)),
        userIsOrganizer: true,
      ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// An account whose calendar list arrives when the test releases it.
class LateCalendars extends GatedProvider {
  LateCalendars(super.accountId);

  final release = Completer<void>();

  @override
  Future<List<Calendar>> listCalendars() async {
    await release.future;
    return super.listCalendars();
  }

  @override
  Future<List<CalendarEvent>> listEvents(
    DateTime fromUtc,
    DateTime toUtc,
  ) async => const [];
}

/// A week of November 2026 by its Sunday, as (start, end).
(DateTime, DateTime) week(int sunday) =>
    (DateTime.utc(2026, 11, sunday), DateTime.utc(2026, 11, sunday + 7));

List<String> titles(CalendarStore store) => [
  for (final e in store.events) e.title,
];

void main() {
  test('paging reads only events: the calendars are read once, and again '
      'on a reload', () async {
    final a = GatedProvider('a');
    final store = CalendarStore([a]);
    for (final sunday in [1, 8, 15]) {
      final shown = store.show(week(sunday).$1, week(sunday).$2);
      await pumpEventQueue();
      a.answer(week(sunday).$1, week(sunday).$2);
      await shown;
    }
    expect(a.calendarReads, 1);
    final reloaded = store.reload();
    await pumpEventQueue();
    a.answer(week(15).$1, week(15).$2);
    await reloaded;
    expect(a.calendarReads, 2);
    expect([for (final c in store.calendars) c.id], ['a']);
  });

  test('a range read before is shown at once and read again, the store '
      'loading until the new answer', () async {
    final a = GatedProvider('a');
    final store = CalendarStore([a]);
    for (final sunday in [1, 8]) {
      final shown = store.show(week(sunday).$1, week(sunday).$2);
      await pumpEventQueue();
      a.answer(week(sunday).$1, week(sunday).$2);
      await shown;
    }
    expect(store.loading, isFalse);

    final heard = <bool>[];
    store.addListener(() => heard.add(store.loading));
    final back = store.show(week(1).$1, week(1).$2);
    expect(heard, [true], reason: 'the first repaint shows the bar');
    expect(titles(store), ['a 1-8']);
    expect(store.loading, isTrue);
    await pumpEventQueue();
    expect(a.asked, [(1, 8), (8, 15), (1, 8)]);
    a.answer(week(1).$1, week(1).$2);
    await back;
    expect(store.loading, isFalse);
  });

  test('the neighbours are read with the range shown, and showing one '
      'waits on that read instead of starting another', () async {
    final a = GatedProvider('a');
    final store = CalendarStore([a]);
    store.show(week(8).$1, week(8).$2, neighbours: [week(1), week(15)]);
    await pumpEventQueue();
    expect(a.asked, [(8, 15), (1, 8), (15, 22)]);

    final next = store.show(
      week(15).$1,
      week(15).$2,
      neighbours: [week(8), week(22)],
    );
    await pumpEventQueue();
    expect(titles(store), isEmpty);
    expect(store.loading, isTrue);
    expect(a.asked, [
      (8, 15),
      (1, 8),
      (15, 22),
      (22, 29),
    ], reason: 'the week before is under way already');
    a.answer(week(15).$1, week(15).$2);
    await next;
    expect(titles(store), ['a 15-22']);
  });

  test('a reload forgets every range but the one shown, which it reads '
      'again with its neighbours', () async {
    final a = GatedProvider('a');
    final store = CalendarStore([a]);
    final shown = store.show(
      week(8).$1,
      week(8).$2,
      neighbours: [week(1), week(15)],
    );
    await pumpEventQueue();
    a.answer(week(8).$1, week(8).$2);
    await shown;
    await pumpEventQueue();
    a.answer(week(1).$1, week(1).$2);
    a.answer(week(15).$1, week(15).$2);
    await pumpEventQueue();

    final reloaded = store.reload();
    expect(titles(store), ['a 8-15']);
    await pumpEventQueue();
    a.answer(week(8).$1, week(8).$2);
    await reloaded;
    await pumpEventQueue();
    expect(a.asked.skip(3), [(8, 15), (1, 8), (15, 22)]);

    store.show(week(1).$1, week(1).$2);
    expect(titles(store), isEmpty, reason: 'its reading is still under way');
  });

  test('a neighbour that cannot be read is no read error', () async {
    final a = GatedProvider('a');
    final store = CalendarStore([a]);
    final shown = store.show(week(8).$1, week(8).$2, neighbours: [week(15)]);
    await pumpEventQueue();
    a.answer(week(8).$1, week(8).$2);
    await shown;
    await pumpEventQueue();
    a.answer(
      week(15).$1,
      week(15).$2,
      error: const ProviderException(503, 'busy'),
    );
    await pumpEventQueue();
    expect(store.errors, isEmpty);
  });

  test('calendars keep the order of the accounts', () async {
    final first = LateCalendars('first'), second = LateCalendars('second');
    final store = CalendarStore([first, second]);
    final shown = store.show(
      DateTime.utc(2026, 11, 23),
      DateTime.utc(2026, 11, 24),
    );
    second.release.complete();
    await pumpEventQueue();
    first.release.complete();
    await shown;
    expect([for (final c in store.calendars) c.accountId], ['first', 'second']);
  });

  test(
    'the range shown last wins, whatever order the answers come in',
    () async {
      final a = GatedProvider('a'), b = GatedProvider('b');
      final store = CalendarStore([a, b]);
      final day = (DateTime.utc(2026, 11, 23), DateTime.utc(2026, 11, 24));
      final agenda = (DateTime.utc(2026, 11, 23), DateTime.utc(2026, 12, 21));

      final first = store.show(day.$1, day.$2);
      await pumpEventQueue();
      final second = store.show(agenda.$1, agenda.$2);
      await pumpEventQueue();

      // The newer reload answers first, the older one last.
      for (final p in [a, b]) {
        p.calls.last.$3.complete();
      }
      await second;
      for (final p in [a, b]) {
        p.calls.first.$3.complete();
      }
      await first;

      expect([for (final e in store.events) e.title], ['a 23-21', 'b 23-21']);
      for (final p in [a, b]) {
        expect(
          [for (final c in p.calls) (c.$1.day, c.$2.day)],
          [(23, 24), (23, 21)],
        );
      }
    },
  );

  test('an account that answers is shown before a slower one', () async {
    final a = GatedProvider('a'), b = GatedProvider('b');
    final store = CalendarStore([a, b]);
    final shown = store.show(
      DateTime.utc(2026, 11, 23),
      DateTime.utc(2026, 11, 24),
    );
    await pumpEventQueue();
    a.calls.single.$3.complete();
    await pumpEventQueue();
    expect([for (final e in store.events) e.title], ['a 23-24']);
    b.calls.single.$3.complete();
    await shown;
    expect([for (final e in store.events) e.title], ['a 23-24', 'b 23-24']);
    expect([for (final c in store.calendars) c.accountId], ['a', 'b']);
  });

  test('an account that does not answer in time is a read error, and the '
      'others are shown', () async {
    final a = GatedProvider('a'), silent = GatedProvider('silent');
    final store = CalendarStore([
      a,
      silent,
    ], readTimeout: const Duration(milliseconds: 50));
    final shown = store.show(
      DateTime.utc(2026, 11, 23),
      DateTime.utc(2026, 11, 24),
    );
    await pumpEventQueue();
    a.calls.single.$3.complete();
    await shown;
    expect([for (final e in store.events) e.title], ['a 23-24']);
    expect(store.errors.keys, ['silent']);
    expect(store.errors['silent'], isA<ReadTimedOut>());
  });

  test('an occurrence moved from its place in the series is cancelled by '
      'the place it was moved from', () async {
    final provider = _Occurrences();
    final store = CalendarStore([provider]);
    await store.cancelOccurrence(
      CalendarEvent(
        providerId: 'work/weekly.ics@20261214T170000Z',
        accountId: provider.accountId,
        calendarId: 'work',
        seriesId: 'work/weekly.ics',
        recurrenceId: DateTime.utc(2026, 12, 14, 17),
        title: 'Weekly, moved an hour later',
        startUtc: DateTime.utc(2026, 12, 14, 18),
        endUtc: DateTime.utc(2026, 12, 14, 18, 30),
        userIsOrganizer: true,
      ),
    );
    expect(provider.cancelled, [
      ('work/weekly.ics', DateTime.utc(2026, 12, 14, 17)),
    ]);
  });

  test('an answer mailed for a copy that could not be saved is not mailed '
      'again on the retry', () async {
    final copy = _FailingCopy();
    final sent = <MailMessage>[];
    final store = CalendarStore([
      copy,
    ], sendMail: (m, _, _) async => sent.add(m));
    final invitation = CalendarEvent(
      providerId: 'home/k65.ics',
      accountId: copy.accountId,
      calendarId: 'home',
      title: 'Roadmap',
      startUtc: DateTime.utc(2026, 12, 4, 15),
      endUtc: DateTime.utc(2026, 12, 4, 16),
      userIsOrganizer: false,
    );
    MailMessage answer(int minute) => MailMessage(
      from: 'me@example.org',
      to: 'troop@gmail.example',
      subject: 'Accepted: Roadmap',
      text: 'Accepted',
      calendar:
          'BEGIN:VCALENDAR\r\nMETHOD:REPLY\r\nBEGIN:VEVENT\r\nUID:k65\r\n'
          'DTSTAMP:20261123T09${minute}00Z\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n',
      calendarMethod: 'REPLY',
      date: DateTime.utc(2026, 11, 23, 9, minute),
      messageId: '<$minute@example.org>',
    );
    final account = MailAccount(
      address: 'me@example.org',
      server: MailServer(
        host: 'mail.example.org',
        port: 465,
        security: MailSecurity.tls,
      ),
    );
    await expectLater(
      store.answerByMail(
        invitation,
        Response.accepted,
        answer(10),
        account,
        'secret',
      ),
      throwsA(isA<AnswerNotSaved>()),
    );
    await store.answerByMail(
      invitation,
      Response.accepted,
      answer(11),
      account,
      'secret',
    );
    expect(sent, hasLength(1));
    expect(copy.saved, [Response.accepted]);
  });

  test('an answer mailed before a restart is not mailed again when the '
      'retry comes after it, and a changed answer is', () async {
    final kept = MemoryKeptList();
    final sent = <MailMessage>[];
    MailMessage answer(String partstat) => MailMessage(
      from: 'me@example.org',
      to: 'troop@gmail.example',
      subject: 'Roadmap',
      text: partstat,
      calendar:
          'BEGIN:VCALENDAR\r\nMETHOD:REPLY\r\nBEGIN:VEVENT\r\nUID:k65\r\n'
          'ATTENDEE;PARTSTAT=$partstat:mailto:me@example.org\r\n'
          'END:VEVENT\r\nEND:VCALENDAR\r\n',
      calendarMethod: 'REPLY',
      date: DateTime.utc(2026, 11, 23, 9),
      messageId: '<$partstat@example.org>',
    );
    final account = MailAccount(
      address: 'me@example.org',
      server: MailServer(
        host: 'mail.example.org',
        port: 465,
        security: MailSecurity.tls,
      ),
    );
    CalendarStore run() => CalendarStore(
      const [],
      sendMail: (m, _, _) async => sent.add(m),
      mailedAnswers: kept,
    );

    await expectLater(
      run().mailAnswer(
        answer('ACCEPTED'),
        account,
        'secret',
        keep: () async => throw const ProviderException(412, 'Precondition'),
      ),
      throwsA(isA<AnswerNotSaved>()),
    );
    expect(sent, hasLength(1));

    var saved = false;
    await run().mailAnswer(
      answer('ACCEPTED'),
      account,
      'secret',
      keep: () async => saved = true,
    );
    expect(sent, hasLength(1));
    expect(saved, isTrue);
    expect(await kept.read(), isEmpty);

    await run().mailAnswer(
      answer('TENTATIVE'),
      account,
      'secret',
      keep: () async {},
    );
    expect(sent, hasLength(2));
  });
  group('a series edit', () {
    final weekly = UtcRecurrence(
      frequency: RecurrenceFrequency.weekly,
      weekdays: {DateTime.tuesday},
    );
    final before = SeriesRule(
      startUtc: DateTime.utc(2026, 12, 15, 16),
      endUtc: DateTime.utc(2026, 12, 15, 17),
      recurrence: weekly,
      cancelled: {DateTime.utc(2026, 12, 22, 16)},
    );
    final occurrence = CalendarEvent(
      providerId: 'work/plan@2026-12-29',
      accountId: 'me',
      calendarId: 'work',
      seriesId: 'work/plan',
      title: 'Plan',
      startUtc: DateTime.utc(2026, 12, 29, 16),
      endUtc: DateTime.utc(2026, 12, 29, 17),
      userIsOrganizer: true,
    );
    EventContent at(int hour) => EventContent(
      title: 'Plan',
      startUtc: DateTime.utc(2026, 12, 15, hour),
      endUtc: DateTime.utc(2026, 12, 15, hour + 1),
    );

    test('cancels again, at the new time, what a service brings back on a '
        'retime', () async {
      final series = _Series(keepsCancelled: false);
      final store = CalendarStore([series]);
      await store.updateSeries(
        occurrence,
        SeriesEdit.retimed(at(18), recurrence: weekly),
        before: before,
      );
      expect(series.updated, hasLength(1));
      expect(series.cancelled, [('work/plan', DateTime.utc(2026, 12, 22, 18))]);
    });

    test('cancels nothing whose day the new rule leaves out', () async {
      final series = _Series(keepsCancelled: false);
      await CalendarStore([series]).updateSeries(
        occurrence,
        SeriesEdit.retimed(
          EventContent(
            title: 'Plan',
            startUtc: DateTime.utc(2026, 12, 16, 16),
            endUtc: DateTime.utc(2026, 12, 16, 17),
          ),
          recurrence: UtcRecurrence(
            frequency: RecurrenceFrequency.weekly,
            weekdays: {DateTime.wednesday},
          ),
        ),
        before: before,
      );
      expect(series.cancelled, isEmpty);
    });

    test(
      'cancels again where a service said it keeps them and did not',
      () async {
        final series = _Series(keepsCancelled: true);
        await CalendarStore([series]).updateSeries(
          occurrence,
          SeriesEdit.retimed(at(18), recurrence: weekly),
          before: before,
        );
        expect(series.cancelled, [
          ('work/plan', DateTime.utc(2026, 12, 22, 18)),
        ]);
      },
    );

    test('a failed cancellation leaves the others sent and the calendar '
        'read again', () async {
      final series = _Series(keepsCancelled: false)
        ..failOn = DateTime.utc(2026, 12, 22, 18);
      final store = CalendarStore([series]);
      await store.show(DateTime.utc(2026, 12, 14), DateTime.utc(2026, 12, 21));
      final listedBefore = series.listed;
      await expectLater(
        store.updateSeries(
          occurrence,
          SeriesEdit.retimed(at(18), recurrence: weekly),
          before: SeriesRule(
            startUtc: before.startUtc,
            endUtc: before.endUtc,
            recurrence: weekly,
            cancelled: {
              DateTime.utc(2026, 12, 22, 16),
              DateTime.utc(2027, 1, 5, 16),
            },
          ),
        ),
        throwsA(isA<ProviderException>()),
      );
      expect(series.cancelled, [('work/plan', DateTime.utc(2027, 1, 5, 18))]);
      expect(series.listed, greaterThan(listedBefore));
    });

    test('cancels nothing the service kept cancelled, nor on a content '
        'edit', () async {
      final keeps = _Series(keepsCancelled: true)
        ..cancelledAfter = {DateTime.utc(2026, 12, 22, 18)};
      await CalendarStore([keeps]).updateSeries(
        occurrence,
        SeriesEdit.retimed(at(18), recurrence: weekly),
        before: before,
      );
      final drops = _Series(keepsCancelled: false);
      await CalendarStore([drops])
          .updateSeries(occurrence, SeriesEdit.content(at(16)), before: before);
      expect([...keeps.cancelled, ...drops.cancelled], isEmpty);
    });

    test('reads the rule at the occurrence opened, and edits only what the '
        'user organizes', () async {
      final series = _Series(keepsCancelled: true);
      final store = CalendarStore([series]);
      await store.seriesRule(occurrence);
      expect(series.ruleAsked.single, ('work/plan', occurrence.startUtc));
      expect(store.editsSeries(occurrence), isTrue);
      expect(
        store.editsSeries(
          CalendarEvent(
            providerId: occurrence.providerId,
            accountId: 'me',
            calendarId: 'work',
            seriesId: 'work/plan',
            title: 'Plan',
            startUtc: occurrence.startUtc,
            endUtc: occurrence.endUtc,
            userIsOrganizer: false,
          ),
        ),
        isFalse,
      );
      expect(CalendarStore([_Occurrences()]).editsSeries(occurrence), isFalse);
    });
  });
}

/// A series keeper that records what it is asked.
class _Series extends _Occurrences implements EditsSeries {
  _Series({required this.keepsCancelled});

  final bool keepsCancelled;
  var cancelledAfter = <DateTime>{};
  DateTime? failOn;
  var listed = 0;
  final updated = <(String, SeriesEdit)>[];
  final ruleAsked = <(String, DateTime?)>[];

  @override
  Future<List<CalendarEvent>> listEvents(DateTime fromUtc, DateTime toUtc) {
    listed++;
    return super.listEvents(fromUtc, toUtc);
  }

  @override
  Future<void> cancelOccurrence(String seriesId, DateTime occurrenceStartUtc) {
    if (occurrenceStartUtc == failOn) {
      throw ProviderException(503, 'Service Unavailable');
    }
    return super.cancelOccurrence(seriesId, occurrenceStartUtc);
  }

  @override
  bool get keepsCancelledOnRetime => keepsCancelled;

  @override
  Future<SeriesRule> seriesRule(String seriesId, {DateTime? atUtc}) async {
    ruleAsked.add((seriesId, atUtc));
    return SeriesRule(
      startUtc: DateTime.utc(2026, 12, 15, 16),
      endUtc: DateTime.utc(2026, 12, 15, 17),
      recurrence: null,
      cancelled: cancelledAfter,
    );
  }

  @override
  Future<CalendarEvent> updateSeries(String seriesId, SeriesEdit edit) async {
    updated.add((seriesId, edit));
    return CalendarEvent(
      providerId: seriesId,
      accountId: accountId,
      calendarId: 'work',
      title: edit.content.title,
      startUtc: edit.content.startUtc,
      endUtc: edit.content.endUtc,
      userIsOrganizer: true,
    );
  }
}

/// An invitation copy whose answer cannot be saved the first time.
class _FailingCopy extends _Occurrences implements AnswersByMail {
  var failSave = true;
  final saved = <Response>[];

  @override
  Future<void> saveAnswer(String id, Response response) async {
    if (failSave) {
      failSave = false;
      throw const ProviderException(503, 'try again later');
    }
    saved.add(response);
  }
}

/// Keeps the occurrences it is asked to cancel.
class _Occurrences implements CalendarProvider {
  _Occurrences();

  @override
  final accountId = 'me';
  final cancelled = <(String, DateTime)>[];

  @override
  Future<List<Calendar>> listCalendars() async => const [];

  @override
  Future<List<CalendarEvent>> listEvents(
    DateTime fromUtc,
    DateTime toUtc,
  ) async => const [];

  @override
  Future<void> cancelOccurrence(
    String seriesId,
    DateTime occurrenceStartUtc,
  ) async => cancelled.add((seriesId, occurrenceStartUtc));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
