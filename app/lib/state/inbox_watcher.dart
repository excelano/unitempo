// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:unitempo_core/unitempo_core.dart';

import '../accounts/accounts.dart';
import 'invitations.dart';
import 'replies.dart';

/// What the watcher needs from an inbox; [ImapSession] in the app.
abstract interface class InboxSession {
  Future<Inbox> selectInbox();
  Future<List<int>> searchUids(String criteria);
  Future<Map<int, CalendarPart>> calendarParts(List<int> uids);

  /// Those of [uids] whose flags carry [keyword].
  Future<Set<int>> withKeyword(List<int> uids, String keyword);
  Future<String> fetchPart(int uid, CalendarPart part);
  Future<void> addKeyword(int uid, String keyword);

  /// True when the inbox changed before [limit]; throws when the server
  /// has no IDLE.
  Future<bool> idle(Duration limit);

  /// Drops the connection without logging out, ending an [idle].
  Future<void> abort();
  Future<void> close();
}

/// A mail account's inbox and the login that reads it.
typedef WatchedInbox = ({
  String address,
  MailServer server,
  String username,
  String password,
});

typedef OpenInbox = Future<InboxSession> Function(WatchedInbox inbox);

/// The keyword on a message whose invitation needs nothing more from the
/// user (SPEC §7.6).
const answeredKeyword = r'$UnitempoAnswered';

/// The inboxes to watch: each mail account on its own server and each
/// iCloud Mail address the user switched on, but none whose address is a
/// Google or Microsoft account, which receives its own invitations.
List<WatchedInbox> watchedInboxes({
  required List<ServerMailAccount> mailAccounts,
  required List<MailSender> senders,
  required Set<String> watchedICloud,
  required List<String> providerAddresses,
}) {
  final skip = {for (final a in providerAddresses) a.toLowerCase()};
  final inboxes = <String, WatchedInbox>{};
  for (final m in mailAccounts) {
    if (!m.watchInbox) continue;
    inboxes[m.address.toLowerCase()] = (
      address: m.address,
      server: m.incoming,
      username: m.username,
      password: m.password,
    );
  }
  for (final s in senders) {
    final address = s.account.address;
    if (s.account.server != iCloudMailServer ||
        !watchedICloud.contains(address)) {
      continue;
    }
    inboxes.putIfAbsent(
      address.toLowerCase(),
      () => (
        address: address,
        server: iCloudMailIncoming,
        username: s.account.username,
        password: s.password,
      ),
    );
  }
  return [
    for (final entry in inboxes.entries)
      if (!skip.contains(entry.key)) entry.value,
  ];
}

/// Reads each watched inbox for invitations, updates and cancellations
/// (SPEC §7.6), hands them to [invitations], and marks the messages it
/// handled; answers to the user's meetings go to [replies], and their
/// messages are left alone. While running it waits in IDLE between passes,
/// or polls a server without IDLE.
class InboxWatcher {
  InboxWatcher({
    required this.accounts,
    required this.invitations,
    required this.replies,
    OpenInbox? open,
    DateTime Function()? now,
    this.window = const Duration(days: 180),
  }) : _open = open ?? _openImap,
       _now = now ?? DateTime.now {
    invitations.onHandled = _mark;
  }

  final Accounts accounts;
  final Invitations invitations;
  final Replies replies;
  final OpenInbox _open;
  final DateTime Function() _now;

  /// How far back an inbox is read for invitations and for answers to the
  /// user's meetings, which can come months before the meeting.
  final Duration window;

  /// The inboxes being watched.
  List<WatchedInbox> watching = const [];

  /// Completes when the marks asked for so far are on the server.
  Future<void> flushed = Future.value();

  final _read = <String, _InboxState>{};
  final _queued = <String, Set<InboxMessage>>{};
  final _scanning = <String>{};
  final _noIdle = <String>{};
  final _passes = <String, Future<void>>{};
  final _sessions = <InboxSession>{};
  var _run = 0;

  /// Watches every inbox of the connected accounts until [stop], starting
  /// over when they change.
  Future<void> start() async {
    final run = ++_run;
    watching = watchedInboxes(
      mailAccounts: accounts.mailAccounts,
      senders: await accounts.mailSenders(),
      watchedICloud: accounts.watchedICloudInboxes,
      providerAddresses: [
        for (final a in accounts.accounts)
          if (a.kind == AccountKind.google || a.kind == AccountKind.microsoft)
            a.email,
      ],
    );
    final addresses = {for (final i in watching) i.address};
    for (final account in [..._read.keys]) {
      if (addresses.contains(account)) continue;
      _read.remove(account);
      invitations.keepOnly(account, 0, const {});
      replies.keepOnly(account, 0, const {});
    }
    for (final inbox in watching) {
      unawaited(_watch(inbox, run));
    }
  }

  /// Ends the watch, dropping the connections waiting in IDLE.
  void stop() {
    _run++;
    for (final session in _sessions) {
      unawaited(session.abort().catchError((Object _) {}));
    }
    _sessions.clear();
  }

  /// One pass over every watched inbox now, beside the running watch.
  Future<void> refresh() async {
    await Future.wait([
      for (final inbox in watching) scan(inbox).catchError((Object _) {}),
    ]);
  }

  Future<void> _watch(WatchedInbox inbox, int run) async {
    while (run == _run) {
      try {
        final session = await _open(inbox);
        if (run != _run) {
          await session.close();
          return;
        }
        _sessions.add(session);
        try {
          await _scanWith(session, inbox);
          if (!_noIdle.contains(inbox.address)) {
            try {
              await session.idle(const Duration(minutes: 25));
              continue;
            } on MailException {
              if (run != _run) return;
              _noIdle.add(inbox.address);
            }
          }
        } finally {
          if (_sessions.remove(session)) await session.close();
        }
        await Future<void>.delayed(const Duration(minutes: 3));
      } on Object {
        await Future<void>.delayed(const Duration(minutes: 1));
      }
    }
  }

  /// One pass over [inbox].
  Future<void> scan(WatchedInbox inbox) async {
    final session = await _open(inbox);
    try {
      await _scanWith(session, inbox);
    } finally {
      await session.close();
    }
  }

  /// Runs [inbox]'s passes one at a time, so a message is read once.
  Future<void> _scanWith(InboxSession session, WatchedInbox inbox) {
    final account = inbox.address;
    final pass = (_passes[account] ?? Future.value())
        .catchError((Object _) {})
        .then((_) => _pass(session, inbox));
    _passes[account] = pass;
    return pass;
  }

  /// Reads [inbox] until it holds no message the pass has not seen: mail
  /// that arrives during a pass is read before the watch waits again.
  Future<void> _pass(InboxSession session, WatchedInbox inbox) async {
    final account = inbox.address;
    _scanning.add(account);
    try {
      var box = await session.selectInbox();
      while (true) {
        await _readOnce(session, account, box);
        final now = await session.selectInbox();
        if (now == box) break;
        box = now;
      }
    } finally {
      _scanning.remove(account);
    }
  }

  Future<void> _readOnce(
    InboxSession session,
    String account,
    Inbox box,
  ) async {
    final state = switch (_read[account]) {
      final known? when known.uidValidity == box.uidValidity => known,
      _ => _InboxState(box.uidValidity),
    };
    _read[account] = state;
    final (validity, read) = (state.uidValidity, state.read);
    final since = _imapDate(_now().toUtc().subtract(window));
    final recent = (await session.searchUids('SINCE $since')).toSet();
    replies.keepOnly(account, validity, recent);
    final fresh = [
      for (final uid in recent)
        if (!read.contains(uid)) uid,
    ]..sort();
    final parts = await session.calendarParts(fresh);
    state.calendars
      ..addAll(parts.keys)
      ..retainAll(recent);
    final handled = await session.withKeyword([
      ...state.calendars,
    ], answeredKeyword);
    final unhandled = {
      for (final uid in state.calendars)
        if (!handled.contains(uid)) uid,
    };
    invitations.keepOnly(account, validity, unhandled);
    for (final uid in fresh) {
      try {
        if (parts[uid] case final part?) {
          await _readMessage(await session.fetchPart(uid, part), (
            account: account,
            uidValidity: validity,
            uid: uid,
            messageId: part.messageId,
          ), isUnhandled: unhandled.contains(uid));
        }
        read.add(uid);
      } on Object {
        // Read again on the next pass.
      }
    }
    await _markQueued(session, account, validity);
  }

  /// Hands the calendar [text] that came in the message [from] to
  /// [replies], or, when it is an invitation still [isUnhandled], to
  /// [invitations].
  Future<void> _readMessage(
    String text,
    InboxMessage from, {
    required bool isUnhandled,
  }) async {
    try {
      replies.receive(text, from: from);
      return;
    } on FormatException {
      // Not a reply.
    }
    if (!isUnhandled) return;
    final ReceivedInvitation invitation;
    try {
      invitation = ReceivedInvitation.parse(text);
    } on FormatException {
      return;
    }
    if (invitation.method == InvitationMethod.publish) return;
    if (!invitation.repeats && invitation.endUtc.isBefore(_now())) return;
    await invitations.receive(text, from: from);
  }

  void _mark(List<InboxMessage> messages) {
    for (final m in messages) {
      (_queued[m.account] ??= {}).add(m);
    }
    for (final account in {for (final m in messages) m.account}) {
      if (_scanning.contains(account)) continue;
      final inbox = watching.where((i) => i.address == account).firstOrNull;
      if (inbox == null) continue;
      flushed = flushed.then((_) async {
        try {
          final session = await _open(inbox);
          try {
            final box = await session.selectInbox();
            await _markQueued(session, account, box.uidValidity);
          } finally {
            await session.close();
          }
        } on Object {
          // Left queued for the next pass.
        }
      });
    }
  }

  Future<void> _markQueued(
    InboxSession session,
    String account,
    int uidValidity,
  ) async {
    final queued = _queued[account] ?? {};
    for (final m in [...queued]) {
      if (m.uidValidity == uidValidity) {
        await session.addKeyword(m.uid, answeredKeyword);
      }
      queued.remove(m);
    }
  }
}

/// What the passes over one inbox know of it: its UIDVALIDITY, the messages
/// read, and those among them that carry a calendar.
final class _InboxState {
  _InboxState(this.uidValidity);

  final int uidValidity;
  final read = <int>{};
  final calendars = <int>{};
}

/// `24-Oct-2026`, as IMAP SEARCH takes a date.
String _imapDate(DateTime t) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${t.day}-${months[t.month - 1]}-${t.year}';
}

Future<InboxSession> _openImap(WatchedInbox inbox) async => _Imap(
  await ImapSession.open(
    inbox.server,
    username: inbox.username,
    password: inbox.password,
  ),
);

final class _Imap implements InboxSession {
  _Imap(this._session);

  final ImapSession _session;

  @override
  Future<Inbox> selectInbox() => _session.selectInbox();

  @override
  Future<List<int>> searchUids(String criteria) =>
      _session.searchUids(criteria);

  @override
  Future<Map<int, CalendarPart>> calendarParts(List<int> uids) =>
      _session.calendarParts(uids);

  @override
  Future<String> fetchPart(int uid, CalendarPart part) =>
      _session.fetchPart(uid, part);

  @override
  Future<Set<int>> withKeyword(List<int> uids, String keyword) =>
      _session.withKeyword(uids, keyword);

  @override
  Future<void> addKeyword(int uid, String keyword) =>
      _session.addKeyword(uid, keyword);

  @override
  Future<bool> idle(Duration limit) => _session.idle(limit);

  @override
  Future<void> abort() => _session.abort();

  @override
  Future<void> close() => _session.close();
}
