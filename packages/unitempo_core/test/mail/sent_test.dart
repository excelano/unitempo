// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';
import 'dart:convert';

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'fakes.dart';

const _imapServer = MailServer(
  host: 'imap.example.com',
  port: 993,
  security: MailSecurity.tls,
);

final _message = MailMessage(
  from: 'me@example.com',
  to: 'organizer@example.com',
  subject: 'Accepted: Café',
  text: 'Bis später',
  date: DateTime.utc(2026, 12, 1, 17, 49, 11),
  messageId: '<x@example.com>',
);

final _account = MailAccount(
  address: 'me@example.com',
  username: 'me',
  incoming: _imapServer,
  server: const MailServer(
    host: 'smtp.example.com',
    port: 465,
    security: MailSecurity.tls,
  ),
);

FakeChannel _smtp() => FakeChannel([
  '220 ready',
  '250-mail.example.com\n250 AUTH PLAIN',
  '235 ok',
  '250 ok',
  '250 ok',
  '354 go',
  '250 ok',
  '221 bye',
]);

FakeImap _imap({String listing = '* LIST (\\Sent) "/" "Sent"\r\n'}) =>
    FakeImap([
      '* OK ready\r\n',
      'A1 OK\r\n',
      '${listing}A2 OK\r\n',
      '+ Ready\r\n',
      'A3 OK\r\n',
      'A4 OK\r\n',
    ]);

Future<bool> _keep(
  FakeChannel smtp,
  FakeImap? imap, {
  MailAccount? account,
  Duration? limit,
}) => sendAndKeep(
  _message,
  account ?? _account,
  'secret',
  smtp: SmtpSender(connect: (_) async => smtp),
  copyLimit: limit ?? const Duration(seconds: 30),
  connect: (_) async => imap ?? (throw const MailException(0, 'refused')),
);

int _dataCommands(FakeChannel smtp) =>
    smtp.written.where((w) => w.trim() == 'DATA').length;

class _StallingImap extends FakeImap {
  _StallingImap(super.script);

  @override
  Future<String> readLine() => script.isEmpty || written.length >= 2
      ? Completer<String>().future
      : super.readLine();
}

void main() {
  test('a sent message is appended to Sent, seen, with its date', () async {
    final smtp = _smtp();
    final imap = _imap();
    expect(await _keep(smtp, imap), isTrue);
    expect(_dataCommands(smtp), 1);
    expect(imap.written[0], 'A1 LOGIN "me" "secret"\r\n');
    expect(
      imap.written.any(
        (w) => w.startsWith(
          'A3 APPEND "Sent" (\\Seen) "01-Dec-2026 17:49:11 +0000" ',
        ),
      ),
      isTrue,
    );
    final length = utf8.encode(_message.encode()).length;
    expect(imap.written[2], endsWith(' {$length}\r\n'));
    expect(imap.written, contains('${_message.encode()}\r\n'));
    expect(imap.closed, isTrue);
  });

  test('a failed append still counts as sent and is not sent again', () async {
    final smtp = _smtp();
    final imap = FakeImap([
      '* OK ready\r\n',
      'A1 OK\r\n',
      '* LIST (\\Sent) "/" "Sent"\r\nA2 OK\r\n',
      '+ Ready\r\n',
      'A3 NO [OVERQUOTA] full\r\n',
      'A4 OK\r\n',
    ]);
    expect(await _keep(smtp, imap), isFalse);
    expect(_dataCommands(smtp), 1);
    expect(imap.closed, isTrue);
  });

  test('a server with no Sent keeps no copy', () async {
    final smtp = _smtp();
    final imap = _imap(listing: '* LIST () "/" "INBOX"\r\n');
    expect(await _keep(smtp, imap), isFalse);
    expect(_dataCommands(smtp), 1);
    expect(imap.written.any((w) => w.contains('APPEND')), isFalse);
    expect(imap.closed, isTrue);
  });

  test('a server that stalls gives up the copy and is dropped', () async {
    final smtp = _smtp();
    final imap = _StallingImap(['* OK ready\r\n', 'A1 OK\r\n']);
    expect(
      await _keep(smtp, imap, limit: const Duration(milliseconds: 50)),
      isFalse,
    );
    expect(_dataCommands(smtp), 1);
    expect(imap.closed, isTrue);
  });

  test('a refused connection or login keeps no copy', () async {
    expect(await _keep(_smtp(), null), isFalse);
    final imap = FakeImap(['* OK ready\r\n', 'A1 NO bad login\r\n']);
    expect(await _keep(_smtp(), imap), isFalse);
    expect(imap.closed, isTrue);
  });

  test('an account with no incoming server only sends', () async {
    final smtp = _smtp();
    final account = MailAccount(
      address: _account.address,
      server: _account.server,
    );
    expect(await _keep(smtp, null, account: account), isFalse);
    expect(_dataCommands(smtp), 1);
  });

  test('a failed send appends nothing', () async {
    final smtp = FakeChannel([
      '220 ready',
      '250-mail.example.com\n250 AUTH PLAIN',
      '535 bad credentials',
      '221 bye',
    ]);
    final imap = _imap();
    await expectLater(_keep(smtp, imap), throwsA(isA<MailException>()));
    expect(imap.written, isEmpty);
  });
}
