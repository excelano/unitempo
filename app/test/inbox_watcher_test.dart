// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/accounts/accounts.dart';
import 'package:unitempo/accounts/secret_store.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo/state/inbox_watcher.dart';
import 'package:unitempo/state/invitations.dart';
import 'package:unitempo/state/kept_list.dart';
import 'package:unitempo/state/replies.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'invitations_test.dart' show CopyKeeper, invitation;

/// An inbox holding [messages] by UID, recording what was done to it. Like
/// iCloud Mail's, its search ignores keywords, which its flags still hold.
class FakeInbox implements InboxSession {
  FakeInbox(this.messages);

  final Map<int, String> messages;
  final marked = <int>[];

  /// The Message-ID header of messages that have one, by UID.
  final messageIds = <int, String>{};

  /// Arrives in the inbox while the first part is being read.
  MapEntry<int, String>? late;
  final searches = <String>[];

  /// When messages arrived; one not listed arrived on the day of the test.
  var arrived = <int, DateTime>{};
  var opened = 0;
  var closed = 0;
  var aborted = 0;

  /// Fail to be read once each.
  var failOnce = <int>{};

  /// When set, IDLE waits until the connection is dropped.
  var waitInIdle = false;
  var idling = false;
  final _dropped = Completer<bool>();

  @override
  Future<Inbox> selectInbox() async =>
      (uidValidity: 7, exists: messages.length);

  @override
  Future<List<int>> searchUids(String criteria) async {
    searches.add(criteria);
    final since = _imapDay(RegExp(r'SINCE (\S+)').firstMatch(criteria)![1]!);
    return [
      for (final uid in messages.keys)
        if (!(arrived[uid] ?? _today).isBefore(since)) uid,
    ];
  }

  @override
  Future<Set<int>> withKeyword(List<int> uids, String keyword) async {
    expect(keyword, r'$UnitempoAnswered');
    return {
      for (final uid in uids)
        if (marked.contains(uid)) uid,
    };
  }

  @override
  Future<Map<int, CalendarPart>> calendarParts(List<int> uids) async => {
    for (final uid in uids)
      if (messages[uid]!.startsWith('BEGIN:VCALENDAR'))
        uid: (
          section: '2',
          encoding: '7bit',
          charset: 'utf-8',
          messageId: messageIds[uid],
        ),
  };

  @override
  Future<String> fetchPart(int uid, CalendarPart part) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    if (failOnce.remove(uid)) throw const MailException(0, 'connection lost');
    if (late case final arriving?) {
      messages[arriving.key] = arriving.value;
      late = null;
    }
    return messages[uid]!;
  }

  @override
  Future<void> addKeyword(int uid, String keyword) async {
    expect(keyword, r'$UnitempoAnswered');
    marked.add(uid);
  }

  @override
  Future<bool> idle(Duration limit) async {
    if (!waitInIdle) return false;
    idling = true;
    return _dropped.future;
  }

  @override
  Future<void> abort() async {
    aborted++;
    if (!_dropped.isCompleted) {
      _dropped.completeError(const MailException(0, 'connection closed'));
    }
  }

  @override
  Future<void> close() async => closed++;
}

final _today = DateTime.utc(2026, 11, 23);

/// `24-Oct-2026` as a day.
DateTime _imapDay(String date) {
  const months = 'JanFebMarAprMayJunJulAugSepOctNovDec';
  final [day, month, year] = date.split('-');
  return DateTime.utc(
    int.parse(year),
    months.indexOf(month) ~/ 3 + 1,
    int.parse(day),
  );
}

/// A CalDAV account holding the user's meeting with Ann, unanswered.
class Meetings implements CalendarProvider {
  @override
  String get accountId => 'me@example.org';

  @override
  Future<List<Calendar>> listCalendars() async => [
    Calendar(id: 'work', accountId: accountId, name: 'Work', writable: true),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(DateTime from, DateTime to) async => [
    CalendarEvent(
      providerId: 'work/plan.ics',
      accountId: accountId,
      calendarId: 'work',
      uid: 'plan-1',
      title: 'Plan',
      startUtc: DateTime.utc(2026, 12, 3, 17),
      endUtc: DateTime.utc(2026, 12, 3, 17, 30),
      userIsOrganizer: true,
      answersByMailMayBeMissing: true,
      attendees: const [
        Attendee(email: 'ann@example.com', status: AttendeeStatus.needsAction),
      ],
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Ann's acceptance of the meeting, as Exchange mails it.
const acceptance =
    'BEGIN:VCALENDAR\r\nMETHOD:REPLY\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\n'
    'ATTENDEE;PARTSTAT=ACCEPTED:mailto:ann@example.com\r\nUID:plan-1\r\n'
    'DTSTART:20261203T170000Z\r\nDTSTAMP:20261123T231446Z\r\n'
    'SEQUENCE:0\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';

void main() {
  late CopyKeeper icloud;
  late CalendarStore store;
  late Invitations invitations;
  late FakeInbox inbox;
  late InboxWatcher watcher;
  const watched = (
    address: 'me@example.org',
    server: MailServer(
      host: 'mail.example.org',
      port: 993,
      security: MailSecurity.tls,
    ),
    username: 'me@example.org',
    password: 'secret',
  );

  Future<void> setUpWith(
    Map<int, String> messages, {
    List<ServerMailAccount> mail = const [],
  }) async {
    icloud = CopyKeeper();
    store = CalendarStore([icloud, Meetings()]);
    await store.show(DateTime.utc(2026, 12), DateTime.utc(2027));
    invitations = Invitations(store: store, kept: MemoryKeptList());
    await invitations.load();
    inbox = FakeInbox(messages);
    final accounts = Accounts(
      secrets: MemorySecretStore(),
      clients: const {},
      openBrowser: (_) async {},
      verifyMail: (_, _) async {},
    );
    for (final m in mail) {
      await accounts.addMailAccount(m);
    }
    watcher = InboxWatcher(
      accounts: accounts,
      invitations: invitations,
      replies: Replies(store),
      open: (_) async {
        inbox.opened++;
        return inbox;
      },
      now: () => DateTime.utc(2026, 11, 23, 12),
    );
  }

  test('a new invitation is held, and its message left alone', () async {
    await setUpWith({40: invitation(), 41: 'Just a note'});
    await watcher.scan(watched);
    expect(invitations.pending.single.uid, 'k65@google.com');
    expect(inbox.marked, isEmpty);
    expect(inbox.searches, ['SINCE 27-May-2026']);
    expect(inbox.closed, 1);
  });

  test('a received invitation remembers its Message-ID', () async {
    await setUpWith({40: invitation(), 41: invitation(uid: 'other@x')});
    inbox.messageIds[40] = '<inv-40@mail.example.com>';
    await watcher.scan(watched);
    expect(
      invitations.messageIdOf('k65@google.com'),
      '<inv-40@mail.example.com>',
    );
    expect(invitations.messageIdOf('other@x'), isNull);
  });

  test('an invitation and its cancellation are both marked', () async {
    await setUpWith({
      40: invitation(),
      42: invitation(method: 'CANCEL', sequence: 1),
    });
    await watcher.scan(watched);
    expect(invitations.pending, isEmpty);
    expect(inbox.marked, unorderedEquals([40, 42]));
  });

  test(
    'one handled before, here or on another device, is not held again',
    () async {
      await setUpWith({40: invitation()});
      inbox.marked.add(40);
      await watcher.scan(watched);
      expect(invitations.pending, isEmpty);
    },
  );

  test('one handled on another device is no longer held', () async {
    await setUpWith({40: invitation()});
    await watcher.scan(watched);
    inbox.marked.add(40);
    await watcher.scan(watched);
    expect(invitations.pending, isEmpty);
  });

  test('passes over one inbox run one at a time', () async {
    await setUpWith({
      40: invitation(),
      42: invitation(method: 'CANCEL', sequence: 1),
    });
    await Future.wait([watcher.scan(watched), watcher.scan(watched)]);
    expect(invitations.pending, isEmpty);
    expect(inbox.marked, unorderedEquals([40, 42]));
  });

  test('mail that arrives during a pass is read before waiting', () async {
    await setUpWith({40: invitation()});
    inbox.late = MapEntry(41, invitation(uid: 'later@google.com'));
    await watcher.scan(watched);
    expect(
      [for (final p in invitations.pending) p.uid],
      ['k65@google.com', 'later@google.com'],
    );
  });

  test('a message is read once, not on every pass', () async {
    await setUpWith({40: invitation()});
    await watcher.scan(watched);
    await watcher.scan(watched);
    expect(invitations.pending, hasLength(1));
  });

  test('answering marks the message, through a new session', () async {
    await setUpWith({40: invitation()});
    await watcher.scan(watched);
    watcher.watching = [watched];
    await invitations.dismiss(invitations.pending.single);
    await watcher.flushed;
    expect(inbox.marked, [40]);
    expect(inbox.opened, 2);
  });

  test('an invitation stays pending until answered, however long ago it '
      'came, up to 180 days', () async {
    await setUpWith({
      40: invitation(),
      41: invitation(uid: 'older@google.com'),
    });
    inbox.arrived = {
      40: DateTime.utc(2026, 9, 1),
      41: DateTime.utc(2026, 5, 1),
    };
    await watcher.scan(watched);
    expect([for (final p in invitations.pending) p.uid], ['k65@google.com']);
    await watcher.scan(watched);
    expect([for (final p in invitations.pending) p.uid], ['k65@google.com']);
  });

  test('an invitation that has ended is skipped and left alone', () async {
    await setUpWith({40: invitation().replaceAll('20261204', '20261101')});
    await watcher.scan(watched);
    expect(invitations.pending, isEmpty);
    expect(inbox.marked, isEmpty);
  });

  test('a message that could not be read is read on the next pass, and '
      'the messages after it on this one', () async {
    await setUpWith({
      40: invitation(),
      41: invitation(uid: 'later@google.com'),
    });
    inbox.failOnce = {40};
    await watcher.scan(watched);
    expect([for (final p in invitations.pending) p.uid], ['later@google.com']);
    await watcher.scan(watched);
    expect([
      for (final p in invitations.pending) p.uid,
    ], unorderedEquals(['k65@google.com', 'later@google.com']));
  });

  test('a published event file is passed over', () async {
    await setUpWith({
      40: invitation(method: 'PUBLISH'),
      41: invitation(uid: 'later@google.com'),
    });
    await watcher.scan(watched);
    expect([for (final p in invitations.pending) p.uid], ['later@google.com']);
  });

  test('a malformed calendar is passed over', () async {
    await setUpWith({
      40: invitation().replaceFirst(RegExp(r'DTSTART[^\r]*'), 'DTSTART:2026'),
      41: invitation(uid: 'later@google.com'),
    });
    await watcher.scan(watched);
    expect([for (final p in invitations.pending) p.uid], ['later@google.com']);
  });

  test('an inbox no longer watched takes its invitations and answers with '
      'it', () async {
    await setUpWith({40: invitation(), 50: acceptance});
    await watcher.scan(watched);
    expect(invitations.pending, hasLength(1));
    await watcher.start();
    expect(invitations.pending, isEmpty);
    expect(
      store.events
          .where((e) => e.uid == 'plan-1')
          .single
          .attendees
          .single
          .status,
      AttendeeStatus.needsAction,
    );
  });

  test('stopping drops the connection of a watch waiting in IDLE', () async {
    await setUpWith(
      {},
      mail: [
        ServerMailAccount(
          address: watched.address,
          outgoing: watched.server,
          incoming: watched.server,
          password: 'secret',
          watchInbox: true,
        ),
      ],
    );
    inbox.waitInIdle = true;
    await watcher.start();
    while (!inbox.idling) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    watcher.stop();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(inbox.aborted, 1);
    expect(inbox.opened, 1);
  });

  group("an answer to the user's meeting", () {
    AttendeeStatus ann() => store.events.single.attendees.single.status;

    test('is shown on the meeting, and its message left alone', () async {
      await setUpWith({50: acceptance});
      await watcher.scan(watched);
      expect(ann(), AttendeeStatus.accepted);
      expect(inbox.marked, isEmpty);
      expect(invitations.pending, isEmpty);
    });

    test('leaves the meeting when its message leaves the inbox', () async {
      await setUpWith({50: acceptance});
      await watcher.scan(watched);
      inbox.messages.remove(50);
      await watcher.scan(watched);
      expect(ann(), AttendeeStatus.needsAction);
    });

    test('is read up to 180 days back', () async {
      await setUpWith({50: acceptance, 51: acceptance});
      inbox.arrived = {
        50: DateTime.utc(2026, 6, 1),
        51: DateTime.utc(2026, 5, 1),
      };
      await watcher.scan(watched);
      expect(ann(), AttendeeStatus.accepted);
      inbox.messages.remove(50);
      await watcher.scan(watched);
      expect(ann(), AttendeeStatus.needsAction);
    });
  });

  test('watches the inboxes switched on, never Google or Microsoft', () {
    final mine = ServerMailAccount(
      address: 'me@example.org',
      outgoing: watched.server,
      incoming: watched.server,
      password: 'secret',
      watchInbox: true,
    );
    final gmail = ServerMailAccount(
      address: 'me@gmail.example',
      outgoing: watched.server,
      incoming: watched.server,
      password: 'secret',
      watchInbox: true,
    );
    final work = ServerMailAccount(
      address: 'me@work.example',
      outgoing: watched.server,
      incoming: watched.server,
      password: 'secret',
    );
    final inboxes = watchedInboxes(
      mailAccounts: [mine, gmail, work],
      senders: [
        MailSender(
          MailAccount(address: 'me@icloud.com', server: iCloudMailServer),
          'app-password',
        ),
        MailSender(
          MailAccount(address: 'other@icloud.com', server: iCloudMailServer),
          'app-password',
        ),
        MailSender(mine.sending, 'secret'),
      ],
      watchedICloud: {'me@icloud.com'},
      providerAddresses: ['me@gmail.example'],
    );
    expect(
      [for (final i in inboxes) (i.address, i.server.host)],
      [
        ('me@example.org', 'mail.example.org'),
        ('me@icloud.com', 'imap.mail.me.com'),
      ],
    );
  });
}
