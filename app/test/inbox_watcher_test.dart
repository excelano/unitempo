// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/accounts/accounts.dart';
import 'package:unitempo/accounts/secret_store.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo/state/inbox_watcher.dart';
import 'package:unitempo/state/invitations.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'invitations_test.dart' show CopyKeeper, invitation;

/// An inbox holding [messages] by UID, recording what was done to it.
class FakeInbox implements InboxSession {
  FakeInbox(this.messages);

  final Map<int, String> messages;
  final marked = <int>[];

  /// Arrives in the inbox while the first part is being read.
  MapEntry<int, String>? late;
  final searches = <String>[];
  var opened = 0;
  var closed = 0;

  @override
  Future<Inbox> selectInbox() async =>
      (uidValidity: 7, exists: messages.length);

  @override
  Future<List<int>> searchUids(String criteria) async {
    searches.add(criteria);
    return [
      for (final uid in messages.keys)
        if (!marked.contains(uid)) uid,
    ];
  }

  @override
  Future<Map<int, CalendarPart>> calendarParts(List<int> uids) async => {
    for (final uid in uids)
      if (messages[uid]!.startsWith('BEGIN:VCALENDAR'))
        uid: (section: '2', encoding: '7bit', charset: 'utf-8'),
  };

  @override
  Future<String> fetchPart(int uid, CalendarPart part) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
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
  Future<bool> idle(Duration limit) async => false;

  @override
  Future<void> close() async => closed++;
}

void main() {
  late CopyKeeper icloud;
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

  Future<void> setUpWith(Map<int, String> messages) async {
    icloud = CopyKeeper();
    final store = CalendarStore([icloud]);
    invitations = Invitations(store: store, kept: MemoryPendingStore());
    await invitations.load();
    inbox = FakeInbox(messages);
    watcher = InboxWatcher(
      accounts: Accounts(
        secrets: MemorySecretStore(),
        clients: const {},
        openBrowser: (_) async {},
      ),
      invitations: invitations,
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
    expect(
      inbox.searches.single,
      r'UNKEYWORD $UnitempoAnswered SINCE 24-Oct-2026',
    );
    expect(inbox.closed, 1);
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
    expect([for (final p in invitations.pending) p.uid], [
      'k65@google.com',
      'later@google.com',
    ]);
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

  test('an invitation that has ended is skipped and left alone', () async {
    await setUpWith({40: invitation().replaceAll('20261204', '20261101')});
    await watcher.scan(watched);
    expect(invitations.pending, isEmpty);
    expect(inbox.marked, isEmpty);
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
