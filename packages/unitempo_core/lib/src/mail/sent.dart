// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'imap.dart';
import 'mail.dart';
import 'smtp.dart';

/// Sends [message] and then keeps a copy in the account's Sent mailbox, as a
/// mail client does. A failed send throws as [SmtpSender.send] does and keeps
/// nothing; the copy never throws, and the result says whether it was kept.
Future<bool> sendAndKeep(
  MailMessage message,
  MailAccount account,
  String password, {
  SmtpSender? smtp,
  ImapConnect? connect,
}) async {
  await (smtp ?? SmtpSender()).send(message, account, password);
  final incoming = account.incoming;
  if (incoming == null) return false;
  ImapSession? session;
  try {
    session = await ImapSession.open(
      incoming,
      username: account.username,
      password: password,
      connect: connect,
    );
    final sent = await session.sentMailbox();
    if (sent == null) return false;
    await session.append(sent, message.encode(), date: message.date);
    return true;
  } on Object {
    return false;
  } finally {
    await session?.close();
  }
}
