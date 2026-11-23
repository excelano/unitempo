// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

String _calendarPart(String encoded) {
  final boundary = RegExp(r'boundary="([^"]+)"').firstMatch(encoded)![1]!;
  final part = encoded.split('--$boundary')[2];
  final body = part.substring(part.indexOf('\r\n\r\n') + 4);
  return utf8.decode(base64.decode(body.replaceAll(RegExp(r'\s'), '')));
}

void main() {
  final invitation = MailInvitation(
    uid: 'k65@google.com',
    sequence: 2,
    organizer: 'troop@gmail.example',
    title: 'Roadmap',
    startUtc: DateTime.utc(2026, 12, 4, 15),
    invitedAddress: 'me@icloud.example',
  );
  final now = DateTime.utc(2026, 11, 23, 12);

  test('a reply carries the invitation\'s UID and SEQUENCE and the answer', () {
    final message = imipReply(
      invitation,
      Response.accepted,
      from: 'me@icloud.example',
      now: now,
    );
    expect(message.to, 'troop@gmail.example');
    expect(message.from, 'me@icloud.example');
    expect(message.subject, 'Accepted: Roadmap');
    expect(
      message.text,
      'me@icloud.example has accepted: Roadmap\n'
      'Friday, December 4 · 15:00 UTC',
    );
    expect(message.calendarMethod, 'REPLY');
    final ics = IcalComponent.parse(message.calendar!);
    expect(ics.text('METHOD'), 'REPLY');
    final event = ics.components.single;
    expect(event.text('UID'), 'k65@google.com');
    expect(event.text('SEQUENCE'), '2');
    expect(event.text('DTSTAMP'), '20261123T120000Z');
    expect(event.text('DTSTART'), '20261204T150000Z');
    expect(event.property('RECURRENCE-ID'), isNull);
    expect(event.property('ORGANIZER')!.value, 'mailto:troop@gmail.example');
    final attendee = event.property('ATTENDEE')!;
    expect(attendee.value, 'mailto:me@icloud.example');
    expect(attendee.params['PARTSTAT'], 'ACCEPTED');
    expect(_calendarPart(message.encode()), message.calendar);
  });

  test('a reply from another address still answers for the invited one', () {
    final message = imipReply(
      invitation,
      Response.declined,
      from: 'me@work.example',
      now: now,
    );
    expect(message.from, 'me@work.example');
    expect(message.text, startsWith('me@icloud.example has declined'));
    final event = IcalComponent.parse(message.calendar!).components.single;
    expect(event.property('ATTENDEE')!.value, 'mailto:me@icloud.example');
    expect(event.property('ATTENDEE')!.params['PARTSTAT'], 'DECLINED');
    expect(message.subject, 'Declined: Roadmap');
  });

  test('one occurrence of a series is named by its RECURRENCE-ID', () {
    final occurrence = MailInvitation(
      uid: 'weekly@google.com',
      sequence: 0,
      organizer: 'troop@gmail.example',
      title: 'Weekly',
      startUtc: DateTime.utc(2026, 12, 14, 17),
      recurrenceId: DateTime.utc(2026, 12, 14, 17),
      invitedAddress: 'me@icloud.example',
    );
    final message = imipReply(
      occurrence,
      Response.tentative,
      from: 'me@icloud.example',
      now: now,
      locale: TimeLocale.de,
    );
    final event = IcalComponent.parse(message.calendar!).components.single;
    expect(event.text('RECURRENCE-ID'), '20261214T170000Z');
    expect(event.property('ATTENDEE')!.params['PARTSTAT'], 'TENTATIVE');
    expect(message.subject, 'Mit Vorbehalt: Weekly');
    expect(
      message.text,
      'me@icloud.example hat mit Vorbehalt zugesagt: Weekly\n'
      'Montag, 14. Dezember · 17:00 UTC',
    );
  });
}
