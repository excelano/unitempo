// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'fakes.dart';

String _literal(String text) => '{${utf8.encode(text).length}}\r\n$text';

const _invite =
    'BEGIN:VCALENDAR\r\nMETHOD:REQUEST\r\nBEGIN:VEVENT\r\nUID:k65@google.com\r\n'
    'END:VEVENT\r\nEND:VCALENDAR\r\n';

void main() {
  final server = const MailServer(
    host: 'mail.example.org',
    port: 993,
    security: MailSecurity.tls,
  );
  Future<ImapSession> open(FakeImap fake) => ImapSession.open(
    server,
    username: 'me@example.org',
    password: 'p"w',
    connect: (_) async => fake,
  );

  test('logs in and opens the inbox, reading its UIDVALIDITY', () async {
    final fake = FakeImap([
      '* OK IMAP ready\r\n',
      'A1 OK logged in\r\n',
      '* 12 EXISTS\r\n* OK [UIDVALIDITY 777] ok\r\nA2 OK [READ-WRITE] done\r\n',
    ]);
    final session = await open(fake);
    final inbox = await session.selectInbox();
    expect(inbox.uidValidity, 777);
    expect(inbox.exists, 12);
    expect(fake.written, [
      'A1 LOGIN "me@example.org" "p\\"w"\r\n',
      'A2 SELECT INBOX\r\n',
    ]);
  });

  test('a refused login is a mail error', () async {
    final fake = FakeImap([
      '* OK ready\r\n',
      'A1 NO [AUTHENTICATIONFAILED] wrong\r\n',
    ]);
    await expectLater(
      open(fake),
      throwsA(
        isA<MailException>().having(
          (e) => e.message,
          'message',
          contains('wrong'),
        ),
      ),
    );
    expect(fake.closed, isTrue);
  });

  test('searches by UID and finds calendar parts in the structure', () async {
    final fake = FakeImap([
      '* OK ready\r\n',
      'A1 OK\r\n',
      '* SEARCH 4 9\r\nA2 OK\r\n',
      '* 1 FETCH (UID 4 BODYSTRUCTURE ("text" "plain" ("charset" "utf-8") NIL NIL "7bit" 12 1 NIL NIL NIL))\r\n'
          '* 2 FETCH (UID 9 BODYSTRUCTURE (("text" "plain" ("charset" "utf-8") NIL NIL "7bit" 12 1 NIL NIL NIL)'
          '("text" "calendar" ("charset" "utf-8" "method" "REQUEST") NIL NIL "base64" 120 2 NIL NIL NIL)'
          '("application" "ics" ("name" "invite.ics") NIL NIL "base64" 120 NIL ("attachment" ("filename" "invite.ics")) NIL) "mixed" ("boundary" "b") NIL NIL))\r\n'
          'A3 OK\r\n',
    ]);
    final session = await open(fake);
    final uids = await session.searchUids(
      'UNKEYWORD \$UnitempoAnswered SINCE 1-Nov-2026',
    );
    expect(uids, [4, 9]);
    final parts = await session.calendarParts(uids);
    expect(parts, {
      9: (section: '2', encoding: 'base64', charset: 'utf-8', messageId: null),
    });
    expect(
      fake.written.last,
      'A3 UID FETCH 4,9 '
      '(BODYSTRUCTURE BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])\r\n',
    );
  });

  test("calendarParts also returns each message's Message-ID", () async {
    const calendar =
        '("text" "calendar" ("charset" "utf-8") NIL NIL "7bit" 120 2 NIL NIL NIL)';
    final fake = FakeImap([
      '* OK ready\r\n',
      'A1 OK\r\n',
      '* 1 FETCH (UID 4 BODYSTRUCTURE $calendar '
          'BODY[HEADER.FIELDS (MESSAGE-ID)] ${_literal('Message-ID: <abc@host>\r\n\r\n')})\r\n'
          '* 2 FETCH (UID 9 BODYSTRUCTURE $calendar '
          'BODY[HEADER.FIELDS (MESSAGE-ID)] ${_literal('Message-ID:\r\n <folded@host>  \r\n\r\n')})\r\n'
          '* 3 FETCH (UID 10 BODYSTRUCTURE $calendar '
          'BODY[HEADER.FIELDS (MESSAGE-ID)] ${_literal('\r\n')})\r\n'
          'A2 OK\r\n',
    ]);
    final session = await open(fake);
    final parts = await session.calendarParts([4, 9, 10]);
    expect(parts[4]!.messageId, '<abc@host>');
    expect(parts[9]!.messageId, '<folded@host>');
    expect(parts[10]!.messageId, isNull);
  });

  test('a part is fetched without marking it read, and decoded', () async {
    final encoded = base64.encode(utf8.encode(_invite));
    final fake = FakeImap([
      '* OK ready\r\n',
      'A1 OK\r\n',
      '* 2 FETCH (UID 9 BODY[2] ${_literal(encoded)})\r\nA2 OK\r\n',
    ]);
    final session = await open(fake);
    final text = await session.fetchPart(9, (
      section: '2',
      encoding: 'base64',
      charset: 'utf-8',
      messageId: null,
    ));
    expect(text, _invite);
    expect(fake.written.last, 'A2 UID FETCH 9 (BODY.PEEK[2])\r\n');
  });

  test('quoted-printable parts are decoded', () async {
    final fake = FakeImap([
      '* OK ready\r\n',
      'A1 OK\r\n',
      '* 2 FETCH (UID 9 BODY[1.2] ${_literal('SUMMARY:Gr=C3=BC=\r\nnde\r\n')})\r\nA2 OK\r\n',
    ]);
    final session = await open(fake);
    expect(
      await session.fetchPart(9, (
        section: '1.2',
        encoding: 'quoted-printable',
        charset: 'utf-8',
        messageId: null,
      )),
      'SUMMARY:Gründe\r\n',
    );
  });

  test('a keyword is set on a message by UID', () async {
    final fake = FakeImap(['* OK ready\r\n', 'A1 OK\r\n', 'A2 OK\r\n']);
    final session = await open(fake);
    await session.addKeyword(9, r'$UnitempoAnswered');
    expect(
      fake.written.last,
      'A2 UID STORE 9 +FLAGS.SILENT (\$UnitempoAnswered)\r\n',
    );
  });

  test('IDLE ends when the server reports new mail', () async {
    final fake = FakeImap([
      '* OK ready\r\n',
      'A1 OK\r\n',
      '+ idling\r\n* 13 EXISTS\r\n',
      'A2 OK IDLE done\r\n',
    ]);
    final session = await open(fake);
    final changed = await session.idle(const Duration(minutes: 1));
    expect(changed, isTrue);
    expect(fake.written.sublist(1), ['A2 IDLE\r\n', 'DONE\r\n']);
  });
  test('the structures of many messages are asked for in runs of UIDs, '
      'a few hundred messages at a time', () async {
    final uids = [
      for (var uid = 1; uid <= 1200; uid++)
        if (uid % 100 != 0) uid,
    ];
    final fake = FakeImap([
      '* OK ready\r\n',
      'A1 OK\r\n',
      'A2 OK\r\n',
      'A3 OK\r\n',
      'A4 OK\r\n',
    ]);
    final session = await open(fake);
    await session.calendarParts(uids);
    expect(fake.written.sublist(1), [
      'A2 UID FETCH 1:99,101:199,201:299,301:399,401:499,501:505 '
          '(BODYSTRUCTURE BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])\r\n',
      'A3 UID FETCH 506:599,601:699,701:799,801:899,901:999,1001:1010 '
          '(BODYSTRUCTURE BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])\r\n',
      'A4 UID FETCH 1011:1099,1101:1199 '
          '(BODYSTRUCTURE BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])\r\n',
    ]);
  });

  test('aborting drops the connection without logging out', () async {
    final fake = FakeImap(['* OK ready\r\n', 'A1 OK\r\n']);
    final session = await open(fake);
    await session.abort();
    expect(fake.closed, isTrue);
    expect(fake.written, hasLength(1));
  });
  test('the messages carrying a keyword are read from their flags, not '
      'searched for, since iCloud Mail searches no keywords', () async {
    final fake = FakeImap([
      '* OK ready\r\n',
      'A1 OK\r\n',
      '* 1 FETCH (UID 4 FLAGS (\\Seen \$UnitempoAnswered))\r\n'
          '* 2 FETCH (UID 9 FLAGS (\\Seen))\r\n'
          '* 3 FETCH (UID 10 FLAGS ())\r\n'
          'A2 OK\r\n',
    ]);
    final session = await open(fake);
    expect(await session.withKeyword([4, 9, 10], r'$UnitempoAnswered'), {4});
    expect(fake.written.last, 'A2 UID FETCH 4,9:10 (FLAGS)\r\n');
    expect(await session.withKeyword([], r'$UnitempoAnswered'), isEmpty);
  });

  group('sentMailbox', () {
    Future<(String?, FakeImap)> find(String listing) async {
      final fake = FakeImap([
        '* OK ready\r\n',
        'A1 OK\r\n',
        '${listing}A2 OK\r\n',
      ]);
      final session = await open(fake);
      return (await session.sentMailbox(), fake);
    }

    test(r'finds the \Sent special-use mailbox', () async {
      final (name, fake) = await find(
        '* LIST (\\HasNoChildren) "." "INBOX"\r\n'
        '* LIST (\\HasNoChildren) "." "Sent"\r\n'
        '* LIST (\\HasNoChildren \\Sent) "." "INBOX.Sent"\r\n',
      );
      expect(name, 'INBOX.Sent');
      expect(fake.written.last, 'A2 LIST "" "*"\r\n');
    });

    test('falls back to the usual names', () async {
      final (name, _) = await find(
        '* LIST (\\HasNoChildren) "/" INBOX\r\n'
        '* LIST (\\HasNoChildren) "/" "sent messages"\r\n'
        '* LIST (\\HasNoChildren) "/" "Sent Mail"\r\n',
      );
      expect(name, 'sent messages');
    });

    test('knows the German names', () async {
      for (final german in [
        'Gesendet',
        'Gesendete Objekte',
        'GESENDETE ELEMENTE',
      ]) {
        final (name, _) = await find(
          '* LIST (\\HasNoChildren) "/" INBOX\r\n'
          '* LIST (\\HasNoChildren) "/" "$german"\r\n',
        );
        expect(name, german);
      }
    });

    test('is null when nothing looks like Sent', () async {
      final (name, _) = await find(
        '* LIST (\\HasNoChildren) "/" INBOX\r\n'
        '* LIST (\\HasNoChildren \\Drafts) "/" "Drafts"\r\n',
      );
      expect(name, isNull);
    });
  });

  group('append', () {
    const message = 'Subject: Grüße\r\n\r\nä\r\n';

    test('writes a literal of the UTF-8 length and waits for the '
        'continuation', () async {
      final fake = FakeImap([
        '* OK ready\r\n',
        'A1 OK\r\n',
        '+ Ready\r\n',
        'A2 OK\r\n',
      ]);
      final session = await open(fake);
      await session.append('INBOX.Sent', message);
      final length = utf8.encode(message).length;
      expect(fake.written.sublist(1), [
        'A2 APPEND "INBOX.Sent" (\\Seen) {$length}\r\n',
        '$message\r\n',
      ]);
    });

    test('with a date writes it as an IMAP date-time', () async {
      final fake = FakeImap([
        '* OK ready\r\n',
        'A1 OK\r\n',
        '+ Ready\r\n',
        'A2 OK\r\n',
      ]);
      final session = await open(fake);
      await session.append(
        'INBOX.Sent',
        message,
        date: DateTime.utc(2026, 12, 1, 17, 49, 11),
      );
      final length = utf8.encode(message).length;
      expect(
        fake.written[1],
        'A2 APPEND "INBOX.Sent" (\\Seen) "01-Dec-2026 17:49:11 +0000" '
        '{$length}\r\n',
      );
    });
  });
}
