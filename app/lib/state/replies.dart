// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:unitempo_core/unitempo_core.dart';

import 'calendar_store.dart';
import 'invitations.dart';

/// The answers to the user's meetings found in the watched inboxes
/// (SPEC §7.6), by the message each came in, shown on the meetings through
/// [store]. Nothing is stored or written: they are read from the inbox
/// again on every run.
class Replies {
  Replies(this.store);

  final CalendarStore store;
  final _byMessage = <InboxMessage, List<MailedAnswer>>{};

  /// Takes the answers in [file], which came in the message [from]. Throws
  /// a [FormatException] when it is no reply.
  void receive(String file, {required InboxMessage from}) {
    _byMessage[from] = MailedAnswer.parseReply(file);
    _show();
  }

  /// Forgets the answers whose message is no longer among [present] in
  /// [account]'s inbox.
  void keepOnly(String account, int uidValidity, Set<int> present) {
    final before = _byMessage.length;
    _byMessage.removeWhere(
      (m, _) =>
          m.account == account &&
          (m.uidValidity != uidValidity || !present.contains(m.uid)),
    );
    if (_byMessage.length != before) _show();
  }

  void _show() => store.showAnswers([for (final a in _byMessage.values) ...a]);
}
