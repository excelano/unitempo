// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/accounts/accounts.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo/state/invitations.dart';
import 'package:unitempo/state/kept_list.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// A Google or Microsoft account, which receives invitations to its own
/// address and holds [held].
class Finder implements CalendarProvider, FindsInvitations {
  Finder(this.held, {this.accountId = 'me@gmail.example'});

  final Map<String, CalendarEvent> held;

  @override
  final String accountId;

  @override
  Future<List<Calendar>> listCalendars() async => const [];

  @override
  Future<List<CalendarEvent>> listEvents(DateTime from, DateTime to) async =>
      const [];

  @override
  Future<CalendarEvent?> findInvitation(
    String uid, {
    DateTime? occurrence,
  }) async => held[uid];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A calendar account that keeps copies in memory, by UID.
class CopyKeeper implements CalendarProvider, KeepsInvitationCopies {
  final copies = <String, (ReceivedInvitation, Response?)>{};
  final log = <String>[];

  /// Refuses the next copy.
  var failSave = false;

  @override
  String get accountId => 'me@icloud.example';

  @override
  Future<List<Calendar>> listCalendars() async => [
    Calendar(id: 'home', accountId: accountId, name: 'Home', writable: true),
    Calendar(id: 'work', accountId: accountId, name: 'Work', writable: true),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(DateTime from, DateTime to) async =>
      const [];

  @override
  Future<CopyRef?> findCopy(ReceivedInvitation invitation) async =>
      switch (copies[invitation.uid]) {
        (final inv, _)? => (
          id: 'copy/${invitation.uid}',
          sequence: inv.sequence,
        ),
        null => null,
      };

  @override
  Future<void> saveCopy(
    String calendarId,
    ReceivedInvitation invitation,
    Response response,
    String attendee,
  ) async {
    if (failSave) {
      failSave = false;
      throw const ProviderException(503, 'try again later');
    }
    log.add('save $calendarId ${invitation.uid} ${response.name} $attendee');
    copies[invitation.uid] = (invitation, response);
  }

  @override
  Future<void> updateCopy(String id, ReceivedInvitation update) async {
    log.add('update $id ${update.sequence}');
    copies[update.uid] = (update, copies[update.uid]!.$2);
  }

  @override
  Future<void> cancelCopy(String id, ReceivedInvitation cancellation) async =>
      log.add('cancel $id');

  @override
  Future<CalendarEvent> copyEvent(String id, {DateTime? occurrence}) async =>
      CalendarEvent(
        providerId: id,
        accountId: accountId,
        calendarId: 'home',
        title: copies[id.substring('copy/'.length)]!.$1.title,
        startUtc: DateTime.utc(2026, 12, 4, 15),
        endUtc: DateTime.utc(2026, 12, 4, 15, 30),
        userIsOrganizer: false,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String invitation({
  String method = 'REQUEST',
  int sequence = 0,
  String uid = 'k65@google.com',
}) => [
  'BEGIN:VCALENDAR',
  'VERSION:2.0',
  'METHOD:$method',
  'BEGIN:VEVENT',
  'UID:$uid',
  'SEQUENCE:$sequence',
  'SUMMARY:Roadmap',
  'DTSTART:20261204T150000Z',
  'DTEND:20261204T153000Z',
  'ORGANIZER:mailto:troop@gmail.example',
  'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:me@example.org',
  'END:VEVENT',
  'END:VCALENDAR',
  '',
].join('\r\n');

void main() {
  late CopyKeeper icloud;
  late CalendarStore store;
  late MemoryKeptList kept;
  late Invitations invitations;
  final sent = <(MailMessage, MailAccount, String)>[];
  final sender = MailSender(
    MailAccount(
      address: 'me@example.org',
      server: const MailServer(
        host: 'mail.example.org',
        port: 465,
        security: MailSecurity.tls,
      ),
    ),
    'secret',
  );

  MailMessage reply(
    ReceivedInvitation held,
    Response response, {
    DateTime? now,
  }) => imipReply(
    held.mailInvitation('me@example.org'),
    response,
    from: 'me@example.org',
    now: now ?? DateTime.utc(2026, 11, 23),
  );

  setUp(() async {
    sent.clear();
    icloud = CopyKeeper();
    store = CalendarStore([
      icloud,
    ], sendMail: (m, a, p) async => sent.add((m, a, p)));
    await store.show(DateTime.utc(2026, 11, 30), DateTime.utc(2026, 12, 7));
    kept = MemoryKeptList();
    invitations = Invitations(store: store, kept: kept);
    await invitations.load();
  });

  test('an event file is no invitation to hold', () async {
    await expectLater(
      invitations.receive(invitation(method: 'PUBLISH')),
      throwsFormatException,
    );
    expect(invitations.pending, isEmpty);
  });

  test('a new invitation is held, kept on the device and shown', () async {
    final outcome = await invitations.receive(invitation());
    expect(outcome.kind, Received.pending);
    expect(invitations.pending.single.uid, 'k65@google.com');
    expect(kept.items, [invitation()]);
    final shown = store.events.single;
    expect(shown.pending, isTrue);
    expect(shown.title, 'Roadmap');
    expect(shown.isInvitation, isTrue);
    expect(icloud.log, isEmpty);
    final again = Invitations(store: store, kept: kept);
    await again.load();
    expect(again.pending.single.uid, 'k65@google.com');
  });

  test(
    'an update replaces the held invitation; an older one does not',
    () async {
      await invitations.receive(invitation());
      final updated = await invitations.receive(invitation(sequence: 2));
      expect(updated.kind, Received.updatedPending);
      expect(invitations.pending.single.sequence, 2);
      await invitations.receive(invitation(sequence: 1));
      expect(invitations.pending.single.sequence, 2);
    },
  );

  test('the same invitation opened again is no update', () async {
    await invitations.receive(invitation());
    final again = await invitations.receive(invitation());
    expect(again.kind, Received.pending);
    expect(invitations.pending, hasLength(1));
  });

  test('a cancellation drops the held invitation', () async {
    await invitations.receive(invitation());
    final outcome = await invitations.receive(
      invitation(method: 'CANCEL', sequence: 1),
    );
    expect(outcome.kind, Received.droppedPending);
    expect(invitations.pending, isEmpty);
    expect(kept.items, isEmpty);
    expect(store.events, isEmpty);
  });

  test(
    'an answer to an invitation opened from a file carries neither',
    () async {
      await invitations.receive(invitation());
      final held = invitations.pending.single;
      final id = invitations.messageIdOf(held.uid);
      expect(id, isNull);
      await invitations.answer(
        held,
        Response.accepted,
        message: imipReply(
          held.mailInvitation('me@example.org'),
          Response.accepted,
          from: 'me@example.org',
          now: DateTime.utc(2026, 11, 23),
          inReplyTo: id,
          references: [?id],
        ),
        sender: sender,
        attendee: 'me@example.org',
        calendarId: 'work',
      );
      final text = sent.single.$1.encode();
      expect(text, isNot(contains('In-Reply-To')));
      expect(text, isNot(contains('References')));
    },
  );

  test('accepting sends the answer, then saves the copy', () async {
    await invitations.receive(invitation());
    final held = invitations.pending.single;
    await invitations.answer(
      held,
      Response.accepted,
      message: reply(held, Response.accepted),
      sender: sender,
      attendee: 'me@example.org',
      calendarId: 'work',
    );
    final (message, account, password) = sent.single;
    expect(message.to, 'troop@gmail.example');
    expect(message.from, 'me@example.org');
    expect(account.server.host, 'mail.example.org');
    expect(password, 'secret');
    expect(icloud.log, ['save work k65@google.com accepted me@example.org']);
    expect(invitations.pending, isEmpty);
    expect(kept.items, isEmpty);
  });

  test('an invitation to an alias is answered from the alias with ATTENDEE '
      'the alias', () async {
    final alias = MailSender(
      MailAccount(
        address: 'dma@example.org',
        server: sender.account.server,
        username: 'me@example.org',
      ),
      'secret',
    );
    await invitations.receive(
      invitation().replaceFirst('me@example.org', 'dma@example.org'),
    );
    final held = invitations.pending.single;
    final invited = held.invitedAddress(['ME@example.org', 'DMA@Example.org']);
    expect(invited, 'dma@example.org');
    await invitations.answer(
      held,
      Response.accepted,
      message: imipReply(
        held.mailInvitation(invited!),
        Response.accepted,
        from: alias.account.address,
        now: DateTime.utc(2026, 11, 23),
      ),
      sender: alias,
      attendee: invited,
      calendarId: 'work',
    );
    final (message, account, _) = sent.single;
    expect(message.from, 'dma@example.org');
    expect(
      message.calendar,
      contains('ATTENDEE;PARTSTAT=ACCEPTED:mailto:dma@example.org'),
    );
    expect(account.username, 'me@example.org');
  });

  test('when the copy cannot be saved, trying again saves it without '
      'mailing the answer twice', () async {
    await invitations.receive(invitation());
    final held = invitations.pending.single;
    icloud.failSave = true;
    Future<void> accept(DateTime now) => invitations.answer(
      held,
      Response.accepted,
      message: reply(held, Response.accepted, now: now),
      sender: sender,
      attendee: 'me@example.org',
      calendarId: 'work',
    );
    await expectLater(
      accept(DateTime.utc(2026, 11, 23, 9)),
      throwsA(isA<ProviderException>()),
    );
    expect(invitations.pending, hasLength(1));
    await accept(DateTime.utc(2026, 11, 23, 9, 1));
    expect(sent, hasLength(1));
    expect(icloud.log, ['save work k65@google.com accepted me@example.org']);
    expect(invitations.pending, isEmpty);
  });

  test('a different answer after a failed copy is mailed', () async {
    await invitations.receive(invitation());
    final held = invitations.pending.single;
    icloud.failSave = true;
    await expectLater(
      invitations.answer(
        held,
        Response.accepted,
        message: reply(held, Response.accepted),
        sender: sender,
        attendee: 'me@example.org',
        calendarId: 'work',
      ),
      throwsA(isA<ProviderException>()),
    );
    await invitations.answer(
      held,
      Response.declined,
      message: reply(held, Response.declined),
      sender: sender,
      attendee: 'me@example.org',
      calendarId: 'work',
    );
    expect(sent, hasLength(2));
  });

  test('declining sends the answer and saves nothing', () async {
    await invitations.receive(invitation());
    await invitations.answer(
      invitations.pending.single,
      Response.declined,
      message: reply(invitations.pending.single, Response.declined),
      sender: sender,
      attendee: 'me@example.org',
      calendarId: 'work',
    );
    expect(sent, hasLength(1));
    expect(icloud.log, isEmpty);
    expect(invitations.pending, isEmpty);
  });

  test('dismissing drops it without an answer', () async {
    await invitations.receive(invitation());
    await invitations.dismiss(invitations.pending.single);
    expect(sent, isEmpty);
    expect(invitations.pending, isEmpty);
  });

  test(
    'once in the calendar, updates and cancellations reach the copy',
    () async {
      await invitations.receive(invitation());
      await invitations.answer(
        invitations.pending.single,
        Response.accepted,
        message: reply(invitations.pending.single, Response.accepted),
        sender: sender,
        attendee: 'me@example.org',
        calendarId: 'home',
      );
      final same = await invitations.receive(invitation());
      expect(same.kind, Received.alreadyInCalendar);
      expect(same.event?.providerId, 'copy/k65@google.com');
      final updated = await invitations.receive(invitation(sequence: 1));
      expect(updated.kind, Received.updatedCopy);
      final cancelled = await invitations.receive(
        invitation(method: 'CANCEL', sequence: 2),
      );
      expect(cancelled.kind, Received.cancelledCopy);
      expect(icloud.log.skip(1), [
        'update copy/k65@google.com 1',
        'cancel copy/k65@google.com',
      ]);
      expect(invitations.pending, isEmpty);
    },
  );

  test('a cancellation of something unknown changes nothing', () async {
    final outcome = await invitations.receive(invitation(method: 'CANCEL'));
    expect(outcome.kind, Received.nothingToCancel);
    expect(icloud.log, isEmpty);
  });

  test('only calendars that keep copies are offered', () {
    expect([for (final c in store.copyCalendars) c.id], ['home', 'work']);
  });

  group('sent to a Google or Microsoft account', () {
    final inGoogle = CalendarEvent(
      providerId: 'primary/k65',
      accountId: 'me@gmail.example',
      calendarId: 'primary',
      title: 'Roadmap',
      startUtc: DateTime.utc(2026, 12, 4, 15),
      endUtc: DateTime.utc(2026, 12, 4, 15, 30),
      userIsOrganizer: false,
      userIsInvited: true,
    );
    String toGmail(String file) =>
        file.replaceFirst('mailto:me@example.org', 'mailto:me@gmail.example');

    Future<Invitations> withFinder(Map<String, CalendarEvent> held) async {
      final store = CalendarStore([icloud, Finder(held)]);
      final found = Invitations(store: store, kept: MemoryKeptList());
      await found.load();
      return found;
    }

    test('an invitation already there opens there, not held', () async {
      final found = await withFinder({'k65@google.com': inGoogle});
      final outcome = await found.receive(toGmail(invitation()));
      expect(outcome.kind, Received.inCalendar);
      expect(outcome.event?.providerId, 'primary/k65');
      expect(found.pending, isEmpty);
      expect(icloud.log, isEmpty);
    });

    test('a cancellation the account already applied opens it', () async {
      final found = await withFinder({'k65@google.com': inGoogle});
      final outcome = await found.receive(
        toGmail(invitation(method: 'CANCEL', sequence: 1)),
      );
      expect(outcome.kind, Received.inCalendar);
    });

    test('the invited account wins over the organizer\'s own', () async {
      final own = CalendarEvent(
        providerId: 'primary/own',
        accountId: 'me@gmail.example',
        calendarId: 'primary',
        title: 'Roadmap',
        startUtc: DateTime.utc(2026, 12, 4, 15),
        endUtc: DateTime.utc(2026, 12, 4, 15, 30),
        userIsOrganizer: true,
      );
      final invited = CalendarEvent(
        providerId: 'outlook/k65',
        accountId: 'me@outlook.example',
        calendarId: 'outlook',
        title: 'Roadmap',
        startUtc: DateTime.utc(2026, 12, 4, 15),
        endUtc: DateTime.utc(2026, 12, 4, 15, 30),
        userIsOrganizer: false,
        userIsInvited: true,
      );
      final store = CalendarStore([
        Finder({'k65@google.com': own}),
        Finder({'k65@google.com': invited}, accountId: 'me@outlook.example'),
      ]);
      final found = Invitations(store: store, kept: MemoryKeptList());
      await found.load();
      final outcome = await found.receive(invitation());
      expect(outcome.event?.providerId, 'outlook/k65');
    });

    test('one organized by an account of the user\'s is still held for the '
        'invited address', () async {
      final own = CalendarEvent(
        providerId: 'primary/own',
        accountId: 'me@gmail.example',
        calendarId: 'primary',
        title: 'Roadmap',
        startUtc: DateTime.utc(2026, 12, 4, 15),
        endUtc: DateTime.utc(2026, 12, 4, 15, 30),
        userIsOrganizer: true,
      );
      final found = await withFinder({'k65@google.com': own});
      final outcome = await found.receive(invitation());
      expect(outcome.kind, Received.pending);
      expect(found.pending, hasLength(1));
    });

    test('a cancellation the account already removed says so', () async {
      final found = await withFinder({});
      final outcome = await found.receive(
        toGmail(invitation(method: 'CANCEL', sequence: 1)),
      );
      expect(outcome.kind, Received.removedByCalendar);
    });
  });

  group('from an inbox', () {
    const first = (
      account: 'me@example.org',
      uidValidity: 7,
      uid: 40,
      messageId: null,
    );
    const second = (
      account: 'me@example.org',
      uidValidity: 7,
      uid: 41,
      messageId: null,
    );
    late List<InboxMessage> handled;
    setUp(() {
      handled = [];
      invitations.onHandled = handled.addAll;
    });

    test('is held, but not kept on the device', () async {
      final outcome = await invitations.receive(invitation(), from: first);
      expect(outcome.kind, Received.pending);
      expect(invitations.pending.single.uid, 'k65@google.com');
      expect(kept.items, isEmpty);
      expect(handled, isEmpty);
    });

    test('an answer carries In-Reply-To and References to the newest '
        'message with a Message-ID', () async {
      const older = (
        account: 'me@example.org',
        uidValidity: 7,
        uid: 38,
        messageId: '<older@host>',
      );
      const newer = (
        account: 'me@example.org',
        uidValidity: 7,
        uid: 39,
        messageId: '<newer@host>',
      );
      await invitations.receive(invitation(), from: older);
      await invitations.receive(invitation(sequence: 1), from: newer);
      await invitations.receive(invitation(sequence: 2), from: first);
      final held = invitations.pending.single;
      final id = invitations.messageIdOf(held.uid);
      expect(id, '<newer@host>');
      await invitations.answer(
        held,
        Response.accepted,
        message: imipReply(
          held.mailInvitation('me@example.org'),
          Response.accepted,
          from: 'me@example.org',
          now: DateTime.utc(2026, 11, 23),
          inReplyTo: id,
          references: [?id],
        ),
        sender: sender,
        attendee: 'me@example.org',
        calendarId: 'work',
      );
      final text = sent.single.$1.encode();
      expect(text, contains('In-Reply-To: <newer@host>\r\n'));
      expect(text, contains('References: <newer@host>\r\n'));
    });

    test('answering marks the message it came from', () async {
      await invitations.receive(invitation(), from: first);
      await invitations.answer(
        invitations.pending.single,
        Response.declined,
        message: reply(invitations.pending.single, Response.declined),
        sender: sender,
        attendee: 'me@example.org',
        calendarId: 'home',
      );
      expect(handled, [first]);
    });

    test('a cancellation drops it and marks both messages', () async {
      await invitations.receive(invitation(), from: first);
      final outcome = await invitations.receive(
        invitation(method: 'CANCEL', sequence: 1),
        from: second,
      );
      expect(outcome.kind, Received.droppedPending);
      expect(invitations.pending, isEmpty);
      expect(handled, unorderedEquals([first, second]));
    });

    test('a message about a copy is marked once applied', () async {
      await invitations.receive(invitation());
      await invitations.answer(
        invitations.pending.single,
        Response.accepted,
        message: reply(invitations.pending.single, Response.accepted),
        sender: sender,
        attendee: 'me@example.org',
        calendarId: 'home',
      );
      await invitations.receive(invitation(sequence: 1), from: second);
      expect(handled, [second]);
    });

    test('a held series keeps an occurrence\'s cancellation and update', () async {
      String series({
        String method = 'REQUEST',
        int sequence = 0,
        String? rid,
        String start = '20261204T150000Z',
      }) => invitation(method: method, sequence: sequence)
          .replaceFirst(
            'SUMMARY:Roadmap',
            'SUMMARY:Roadmap\r\n${rid == null ? 'RRULE:FREQ=WEEKLY;COUNT=3' : 'RECURRENCE-ID:$rid'}',
          )
          .replaceFirst('DTSTART:20261204T150000Z', 'DTSTART:$start');
      await invitations.receive(series(), from: first);
      final cancelled = await invitations.receive(
        series(
          method: 'CANCEL',
          sequence: 1,
          rid: '20261211T150000Z',
          start: '20261211T150000Z',
        ),
        from: second,
      );
      expect(cancelled.kind, Received.updatedPending);
      final held = invitations.pending.single;
      expect(held.repeats, isTrue);
      expect(
        held.calendar.components
            .where((c) => c.name == 'VEVENT' && c.text('STATUS') == 'CANCELLED')
            .single
            .text('RECURRENCE-ID'),
        '20261211T150000Z',
      );
      const third = (
        account: 'me@example.org',
        uidValidity: 7,
        uid: 42,
        messageId: null,
      );
      await invitations.receive(
        series(sequence: 1, rid: '20261218T150000Z', start: '20261218T160000Z'),
        from: third,
      );
      expect(invitations.pending.single.repeats, isTrue);
      expect(
        invitations.pending.single.calendar.components
            .where((c) => c.name == 'VEVENT')
            .length,
        3,
      );
      await invitations.dismiss(invitations.pending.single);
      expect(handled, unorderedEquals([first, second, third]));
    });

    test('one another device handled is no longer held', () async {
      await invitations.receive(invitation(), from: first);
      invitations.keepOnly('me@example.org', 7, const {});
      expect(invitations.pending, isEmpty);
      expect(handled, isEmpty);
    });

    test('one also opened from a file stays', () async {
      await invitations.receive(invitation(), from: first);
      await invitations.receive(invitation());
      invitations.keepOnly('me@example.org', 7, const {});
      expect(invitations.pending, hasLength(1));
      expect(kept.items, hasLength(1));
    });
  });
}
