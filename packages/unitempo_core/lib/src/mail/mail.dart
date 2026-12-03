// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';
import 'dart:math';

import '../time/time_locale.dart';

enum MailSecurity {
  /// TLS from the first byte, usually port 465.
  tls,

  /// Plain at first, then upgraded with STARTTLS, usually port 587.
  startTls,
}

final class MailServer {
  const MailServer({
    required this.host,
    required this.port,
    required this.security,
  });

  final String host;
  final int port;
  final MailSecurity security;
}

/// An address the user sends from, and the outgoing server that sends it.
/// The password is kept apart, in secure storage.
final class MailAccount {
  MailAccount({
    required this.address,
    required this.server,
    String? username,
    this.incoming,
  }) : username = username ?? address;

  final String address;
  final MailServer server;

  /// The IMAP server where the account's Sent folder lives.
  final MailServer? incoming;
  final String username;
}

/// iCloud Mail's outgoing server, which logs in with the iCloud Mail address
/// and an app-specific password.
const iCloudMailServer = MailServer(
  host: 'smtp.mail.me.com',
  port: 587,
  security: MailSecurity.startTls,
);

/// iCloud Mail's incoming server, with the same login.
const iCloudMailIncoming = MailServer(
  host: 'imap.mail.me.com',
  port: 993,
  security: MailSecurity.tls,
);

bool isICloudMailAddress(String address) => const {
  'icloud.com',
  'me.com',
  'mac.com',
}.contains(address.split('@').last.toLowerCase());

final class MailException implements Exception {
  const MailException(this.code, this.message, {this.refused});

  /// The server's reply code, or 0 when the server never answered.
  final int code;
  final String message;

  /// The recipient the server refused for good, when that is the error.
  final String? refused;

  @override
  String toString() => 'MailException($code): $message';
}

/// Sends mail as one of the user's own addresses.
abstract interface class MailOutbox {
  /// Whether mail can be sent from [address].
  bool sendsFrom(String address);

  Future<void> send(MailMessage message);

  /// The language of the text that goes with an invitation.
  TimeLocale get locale;
}

/// A plain-text message, optionally with an iCalendar alternative.
final class MailMessage {
  MailMessage({
    required this.from,
    required this.to,
    required this.subject,
    required this.text,
    this.calendar,
    this.calendarMethod,
    required this.date,
    required this.messageId,
    this.inReplyTo,
    this.references = const [],
  });

  final String from, to, subject, text;

  /// A VCALENDAR sent as `text/calendar`, beside [text].
  final String? calendar;

  /// The iTIP method of [calendar]: REPLY, REQUEST or CANCEL.
  final String? calendarMethod;
  final DateTime date;

  /// `<unique@domain>`
  final String messageId;

  /// The Message-ID of the message this one answers.
  final String? inReplyTo;

  /// The Message-IDs of the thread this one belongs to, oldest first.
  final List<String> references;

  /// The message as sent, with CRLF line ends.
  String encode() {
    final lines = [
      'From: $from',
      'To: $to',
      'Subject: ${_header(subject)}',
      'Date: ${_date(date)}',
      'Message-ID: $messageId',
      if (inReplyTo case final id?) 'In-Reply-To: $id',
      if (references.isNotEmpty) 'References: ${references.join(' ')}',
      'MIME-Version: 1.0',
    ];
    final text = _part('text/plain; charset=utf-8', this.text);
    if (calendar case final calendar?) {
      final boundary = '=_unitempo_${messageId.hashCode.toRadixString(16)}';
      lines
        ..add('Content-Type: multipart/alternative; boundary="$boundary"')
        ..add('')
        ..add('--$boundary')
        ..addAll(text)
        ..add('--$boundary')
        ..addAll(
          _part(
            'text/calendar; charset=utf-8; method=${calendarMethod ?? 'REQUEST'}',
            calendar,
          ),
        )
        ..add('--$boundary--');
    } else {
      lines.addAll(text);
    }
    return '${lines.join('\r\n')}\r\n';
  }
}

/// `<random@domain of [address]>`
String newMessageId(String address) {
  final random = Random.secure();
  final id = [
    for (var i = 0; i < 16; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
  return '<$id@${address.split('@').last}>';
}

List<String> _part(String contentType, String body) {
  final encoded = base64.encode(
    utf8.encode(body.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n')),
  );
  return [
    'Content-Type: $contentType',
    'Content-Transfer-Encoding: base64',
    '',
    for (var i = 0; i < encoded.length; i += 76)
      encoded.substring(i, min(i + 76, encoded.length)),
  ];
}

/// [value] as it is when it is short ASCII, otherwise as encoded words of
/// whole characters, folded so no line passes 78 characters.
String _header(String value) {
  if (value.length <= 60 && value.codeUnits.every((c) => c >= 32 && c < 127)) {
    return value;
  }
  final words = <String>[];
  final chunk = <int>[];
  void flush() {
    words.add('=?utf-8?B?${base64.encode(chunk)}?=');
    chunk.clear();
  }

  for (final rune in value.runes) {
    final bytes = utf8.encode(String.fromCharCode(rune));
    if (chunk.length + bytes.length > 39) flush();
    chunk.addAll(bytes);
  }
  if (chunk.isNotEmpty) flush();
  return words.join('\r\n ');
}

String _date(DateTime instant) {
  final t = instant.toUtc();
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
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
  String two(int n) => n.toString().padLeft(2, '0');
  return '${days[t.weekday - 1]}, ${two(t.day)} ${months[t.month - 1]} '
      '${t.year} ${two(t.hour)}:${two(t.minute)}:${two(t.second)} +0000';
}
