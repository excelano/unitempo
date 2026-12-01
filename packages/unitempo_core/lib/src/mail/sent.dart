// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'imap.dart';
import 'mail.dart';
import 'smtp.dart';

/// Sends [message] and then keeps a copy in the account's Sent mailbox, as a
/// mail client does. A failed send throws as [SmtpSender.send] does and keeps
/// nothing; the copy never throws, gives up after [copyLimit], and the result
/// says whether it was kept.
Future<bool> sendAndKeep(
  MailMessage message,
  MailAccount account,
  String password, {
  SmtpSender? smtp,
  ImapConnect? connect,
  Duration copyLimit = const Duration(seconds: 30),
}) async {
  await (smtp ?? SmtpSender()).send(message, account, password);
  final incoming = account.incoming;
  if (incoming == null) return false;
  ImapChannel? channel;
  var abandoned = false;
  var kept = false;
  Future<ImapChannel> open(MailServer server) async {
    final opened = await (connect ?? ImapSession.connect)(server);
    if (abandoned) {
      await opened.close();
      throw const MailException(0, 'the copy was given up');
    }
    return channel = opened;
  }

  try {
    await (() async {
      final session = await ImapSession.open(
        incoming,
        username: account.username,
        password: password,
        connect: open,
      );
      final sent = await session.sentMailbox();
      if (sent == null) throw const MailException(0, 'no Sent mailbox');
      await session.append(sent, message.encode(), date: message.date);
      kept = true;
      await session.close();
    })().timeout(copyLimit);
  } on Object {
    abandoned = true;
    await channel?.close();
  }
  return kept;
}
