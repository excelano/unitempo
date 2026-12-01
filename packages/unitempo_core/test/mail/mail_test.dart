// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// The headers of [part] and its decoded body.
(Map<String, String>, String) _part(String part) {
  final split = part.indexOf('\r\n\r\n');
  final headers = <String, String>{};
  for (final line
      in part
          .substring(0, split)
          .replaceAll(RegExp('\r\n[ \t]'), ' ')
          .split('\r\n')) {
    final colon = line.indexOf(':');
    headers[line.substring(0, colon).toLowerCase()] = line
        .substring(colon + 1)
        .trim();
  }
  final body = part.substring(split + 4);
  return (
    headers,
    headers['content-transfer-encoding'] == 'base64'
        ? utf8.decode(base64.decode(body.replaceAll(RegExp(r'\s'), '')))
        : body,
  );
}

void main() {
  final message = MailMessage(
    from: 'me@icloud.example',
    to: 'organizer@example.com',
    subject: 'Zugesagt: Planung für März',
    text: 'me@icloud.example hat zugesagt.\nFreitag, 13. März · 15:00 UTC',
    calendar: 'BEGIN:VCALENDAR\r\nMETHOD:REPLY\r\nEND:VCALENDAR\r\n',
    calendarMethod: 'REPLY',
    date: DateTime.utc(2026, 3, 9, 8, 5, 3),
    messageId: '<abc@icloud.example>',
  );
  final encoded = message.encode();
  final (headers, _) = _part(encoded);

  test('headers carry the sender, recipient, date and an encoded subject', () {
    expect(headers['from'], 'me@icloud.example');
    expect(headers['to'], 'organizer@example.com');
    expect(headers['date'], 'Mon, 09 Mar 2026 08:05:03 +0000');
    expect(headers['message-id'], '<abc@icloud.example>');
    expect(headers['mime-version'], '1.0');
    expect(
      headers['subject'],
      '=?utf-8?B?${base64.encode(utf8.encode('Zugesagt: Planung für März'))}?=',
    );
  });

  test('encode writes In-Reply-To and References when given', () {
    final reply = MailMessage(
      from: 'a@example.com',
      to: 'b@example.com',
      subject: 'Accepted: Sync',
      text: 'ok',
      date: DateTime.utc(2026),
      messageId: '<x@example.com>',
      inReplyTo: '<a@x>',
      references: ['<r@x>', '<a@x>'],
    );
    final h = _part(reply.encode()).$1;
    expect(h['in-reply-to'], '<a@x>');
    expect(h['references'], '<r@x> <a@x>');
  });

  test('encode writes neither when absent', () {
    expect(headers.containsKey('in-reply-to'), isFalse);
    expect(headers.containsKey('references'), isFalse);
  });

  test('an ASCII subject is left as it is', () {
    final plain = MailMessage(
      from: 'a@example.com',
      to: 'b@example.com',
      subject: 'Accepted: Sync',
      text: 'ok',
      date: DateTime.utc(2026),
      messageId: '<x@example.com>',
    );
    expect(_part(plain.encode()).$1['subject'], 'Accepted: Sync');
    expect(_part(plain.encode()).$1['content-type'], startsWith('text/plain'));
  });

  test(
    'the text and the calendar are alternatives, each in base64, CRLF only',
    () {
      final boundary = RegExp(
        r'boundary="([^"]+)"',
      ).firstMatch(headers['content-type']!)![1]!;
      expect(headers['content-type'], startsWith('multipart/alternative;'));
      final parts = encoded.split('--$boundary');
      expect(parts.last.trim(), '--');
      final (textHeaders, text) = _part(parts[1].substring(2));
      final (calendarHeaders, calendar) = _part(parts[2].substring(2));
      expect(textHeaders['content-type'], 'text/plain; charset=utf-8');
      expect(
        text,
        'me@icloud.example hat zugesagt.\r\nFreitag, 13. März · 15:00 UTC',
      );
      expect(
        calendarHeaders['content-type'],
        'text/calendar; charset=utf-8; method=REPLY',
      );
      expect(calendar, contains('METHOD:REPLY'));
      expect(encoded.replaceAll('\r\n', ''), isNot(contains('\n')));
      for (final line in encoded.split('\r\n')) {
        expect(line.length, lessThanOrEqualTo(78));
      }
    },
  );

  test('iCloud Mail addresses are recognized', () {
    expect(isICloudMailAddress('Someone@iCloud.com'), isTrue);
    expect(isICloudMailAddress('someone@me.com'), isTrue);
    expect(isICloudMailAddress('someone@mac.com'), isTrue);
    expect(isICloudMailAddress('someone@example.com'), isFalse);
    expect(iCloudMailServer.host, 'smtp.mail.me.com');
    expect(iCloudMailServer.port, 587);
    expect(iCloudMailServer.security, MailSecurity.startTls);
  });
}
