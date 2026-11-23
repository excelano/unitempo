// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// An account whose answers are released by the test, one call at a time.
class GatedProvider implements CalendarProvider {
  GatedProvider(this.accountId);

  @override
  final String accountId;
  final calls = <(DateTime, DateTime, Completer<void>)>[];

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

void main() {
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
}
