// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'mail.dart';

/// One connection to a mail server, line by line.
abstract interface class SmtpChannel {
  Future<String> readLine();
  void write(String data);

  /// Upgrades the connection to TLS after the server agreed to STARTTLS.
  Future<void> startTls();
  Future<void> close();
}

typedef SmtpConnect = Future<SmtpChannel> Function(MailServer server);

/// Sends mail through an account's outgoing server: TLS or STARTTLS, then
/// AUTH PLAIN or LOGIN. A server that offers no TLS is refused before the
/// password is sent.
final class SmtpSender {
  SmtpSender({SmtpConnect? connect})
    : _connect = connect ?? _SocketChannel.open;

  final SmtpConnect _connect;

  Future<void> send(
    MailMessage message,
    MailAccount account,
    String password,
  ) => _signedIn(account, password, (channel, session) async {
    await session.command('MAIL FROM:<${message.from}>', 250);
    try {
      await session.command('RCPT TO:<${message.to}>', 250);
    } on MailException catch (e) {
      if (e.code < 500) rethrow;
      throw MailException(e.code, e.message, refused: message.to);
    }
    await session.command('DATA', 354);
    final body = message
        .encode()
        .split('\r\n')
        .map((l) => l.startsWith('.') ? '.$l' : l)
        .join('\r\n');
    channel.write('$body.\r\n');
    await session.expect(250);
  });

  /// Signs in to [account]'s server and quits, so a wrong server or
  /// password fails here.
  Future<void> verify(MailAccount account, String password) =>
      _signedIn(account, password, (_, _) async {});

  Future<void> _signedIn(
    MailAccount account,
    String password,
    Future<void> Function(SmtpChannel channel, _Session session) work,
  ) async {
    final channel = await _connect(account.server);
    final session = _Session(channel);
    try {
      await session.expect(220);
      var extensions = await session.ehlo();
      if (account.server.security == MailSecurity.startTls) {
        if (!extensions.contains('STARTTLS')) {
          throw const MailException(0, 'the server does not offer STARTTLS');
        }
        await session.command('STARTTLS', 220);
        await channel.startTls();
        extensions = await session.ehlo();
      }
      final auth = extensions
          .where((e) => e.startsWith('AUTH '))
          .expand((e) => e.split(' ').skip(1))
          .toSet();
      if (auth.contains('PLAIN')) {
        await session.command(
          'AUTH PLAIN ${base64.encode(utf8.encode('\u0000${account.username}\u0000$password'))}',
          235,
        );
      } else {
        await session.command('AUTH LOGIN', 334);
        await session.command(
          base64.encode(utf8.encode(account.username)),
          334,
        );
        await session.command(base64.encode(utf8.encode(password)), 235);
      }
      await work(channel, session);
      channel.write('QUIT\r\n');
      try {
        await session.expect(221);
      } on Object {
        // The work is done; a rough goodbye changes nothing.
      }
    } on Object {
      channel.write('QUIT\r\n');
      rethrow;
    } finally {
      await channel.close();
    }
  }
}

final class _Session {
  _Session(this.channel);

  final SmtpChannel channel;

  /// Reads one reply, which may run over several lines, and returns its
  /// lines without the code.
  Future<List<String>> expect(int code) async {
    final lines = <String>[];
    while (true) {
      final line = await channel.readLine();
      if (line.length < 3) {
        throw MailException(0, 'unexpected reply: $line');
      }
      lines.add(line.length > 4 ? line.substring(4) : '');
      if (line.length == 3 || line[3] != '-') {
        final got = int.tryParse(line.substring(0, 3)) ?? 0;
        if (got != code && !(code == 250 && got == 251)) {
          throw MailException(got, lines.join(' '));
        }
        return lines;
      }
    }
  }

  Future<List<String>> command(String line, int code) {
    channel.write('$line\r\n');
    return expect(code);
  }

  Future<List<String>> ehlo() async => [
    for (final e in await command('EHLO [127.0.0.1]', 250)) e.toUpperCase(),
  ];
}

final class _SocketChannel implements SmtpChannel {
  _SocketChannel(this._host, this._socket) {
    _listen();
  }

  static Future<SmtpChannel> open(MailServer server) async {
    final timeout = const Duration(seconds: 30);
    final socket = server.security == MailSecurity.tls
        ? await SecureSocket.connect(server.host, server.port, timeout: timeout)
        : await Socket.connect(server.host, server.port, timeout: timeout);
    return _SocketChannel(server.host, socket);
  }

  final String _host;
  Socket _socket;
  late StreamIterator<String> _lines;

  void _listen() => _lines = StreamIterator(
    utf8.decoder.bind(_socket).transform(const LineSplitter()),
  );

  @override
  Future<String> readLine() async {
    if (!await _lines.moveNext().timeout(const Duration(seconds: 60))) {
      throw const MailException(0, 'the server closed the connection');
    }
    return _lines.current;
  }

  @override
  void write(String data) => _socket.write(data);

  @override
  Future<void> startTls() async {
    _socket = await SecureSocket.secure(_socket, host: _host);
    _listen();
  }

  @override
  Future<void> close() async {
    await _lines.cancel();
    _socket.destroy();
  }
}
