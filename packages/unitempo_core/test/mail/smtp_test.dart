// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// A mail server that answers each command from [script] in turn and
/// records what the client wrote.
class FakeChannel implements SmtpChannel {
  FakeChannel(this.script);

  /// The server's replies: the greeting first, then one per command.
  final List<String> script;
  final written = <String>[];
  var secured = false;
  var closed = false;
  var _next = 0;
  final _pending = <String>[];

  @override
  Future<String> readLine() async {
    if (_pending.isEmpty) _pending.addAll(script[_next++].split('\n'));
    return _pending.removeAt(0);
  }

  @override
  void write(String data) => written.add(data);

  @override
  Future<void> startTls() async => secured = true;

  @override
  Future<void> close() async => closed = true;
}

const _ehlo =
    '250-smtp.example.com\n250-STARTTLS\n250-AUTH LOGIN PLAIN\n250 8BITMIME';

void main() {
  final account = MailAccount(
    address: 'me@icloud.example',
    server: const MailServer(
      host: 'smtp.example.com',
      port: 587,
      security: MailSecurity.startTls,
    ),
  );
  final message = MailMessage(
    from: 'me@icloud.example',
    to: 'organizer@example.com',
    subject: 'Accepted: Sync',
    text: 'line one\n.starts with a dot',
    date: DateTime.utc(2026),
    messageId: '<x@icloud.example>',
  );

  test('sends after STARTTLS and AUTH PLAIN, with dot-stuffing', () async {
    final channel = FakeChannel([
      '220 smtp.example.com ESMTP',
      _ehlo,
      '220 2.0.0 Ready to start TLS',
      _ehlo,
      '235 2.7.0 Authentication successful',
      '250 2.1.0 Sender OK',
      '250 2.1.5 Recipient OK',
      '354 Start mail input',
      '250 2.0.0 Queued',
      '221 2.0.0 Bye',
    ]);
    await SmtpSender(
      connect: (server) async => channel,
    ).send(message, account, 'app-password');
    expect(channel.secured, isTrue);
    expect(channel.closed, isTrue);
    final commands = [
      for (final w in channel.written)
        if (!w.contains('Subject:')) w.trim(),
    ];
    expect(commands, [
      'EHLO [127.0.0.1]',
      'STARTTLS',
      'EHLO [127.0.0.1]',
      'AUTH PLAIN ${base64.encode(utf8.encode('\u0000me@icloud.example\u0000app-password'))}',
      'MAIL FROM:<me@icloud.example>',
      'RCPT TO:<organizer@example.com>',
      'DATA',
      'QUIT',
    ]);
    final data = channel.written.firstWhere((w) => w.contains('Subject:'));
    expect(data, endsWith('\r\n.\r\n'));
    expect(data, isNot(contains('\r\n.starts')));
  });

  test('a server offering only AUTH LOGIN gets the login exchange', () async {
    final channel = FakeChannel([
      '220 ready',
      '250-mail.example.com\n250 AUTH LOGIN',
      '334 VXNlcm5hbWU6',
      '334 UGFzc3dvcmQ6',
      '235 ok',
      '250 ok',
      '250 ok',
      '354 go',
      '250 ok',
      '221 bye',
    ]);
    final implicit = MailAccount(
      address: 'me@example.com',
      username: 'me',
      server: const MailServer(
        host: 'mail.example.com',
        port: 465,
        security: MailSecurity.tls,
      ),
    );
    await SmtpSender(
      connect: (server) async => channel,
    ).send(message, implicit, 'secret');
    expect(channel.secured, isFalse);
    expect(channel.written.sublist(1, 4), [
      'AUTH LOGIN\r\n',
      '${base64.encode(utf8.encode('me'))}\r\n',
      '${base64.encode(utf8.encode('secret'))}\r\n',
    ]);
    expect(channel.written[4], 'MAIL FROM:<me@icloud.example>\r\n');
  });

  test('a refused password is a mail error with its code', () async {
    final channel = FakeChannel([
      '220 ready',
      _ehlo,
      '220 go ahead',
      _ehlo,
      '535 5.7.8 Authentication credentials invalid',
      '221 bye',
    ]);
    await expectLater(
      SmtpSender(
        connect: (server) async => channel,
      ).send(message, account, 'wrong'),
      throwsA(
        isA<MailException>()
            .having((e) => e.code, 'code', 535)
            .having((e) => e.message, 'message', contains('credentials')),
      ),
    );
    expect(channel.closed, isTrue);
    expect(channel.written, isNot(contains(startsWith('MAIL FROM'))));
  });

  test('checking an account signs in and quits without sending', () async {
    final channel = FakeChannel([
      '220 ready',
      _ehlo,
      '220 go ahead',
      _ehlo,
      '235 ok',
      '221 bye',
    ]);
    await SmtpSender(
      connect: (server) async => channel,
    ).verify(account, 'app-password');
    expect(channel.written.last, 'QUIT\r\n');
    expect(channel.written.where((w) => w.startsWith('MAIL')), isEmpty);
    expect(channel.closed, isTrue);
  });

  test('a server without STARTTLS is refused before the password', () async {
    final channel = FakeChannel([
      '220 ready',
      '250-old.example.com\n250 AUTH PLAIN',
    ]);
    await expectLater(
      SmtpSender(
        connect: (server) async => channel,
      ).send(message, account, 'app-password'),
      throwsA(isA<MailException>()),
    );
    expect(channel.written.where((w) => w.startsWith('AUTH')), isEmpty);
  });
}
