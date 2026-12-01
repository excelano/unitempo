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
  Future<ImapChannel> open(MailServer server) async =>
      channel = await (connect ?? ImapSession.connect)(server);
  ImapSession? session;
  try {
    await (() async {
      session = await ImapSession.open(
        incoming,
        username: account.username,
        password: password,
        connect: open,
      );
      final sent = await session!.sentMailbox();
      if (sent == null) throw const MailException(0, 'no Sent mailbox');
      await session!.append(sent, message.encode(), date: message.date);
    })().timeout(copyLimit);
    await session!.close();
    return true;
  } on Object {
    await channel?.close();
    return false;
  }
}
