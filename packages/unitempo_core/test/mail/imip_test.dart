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

  test('a reply carries the answered message\'s ids', () {
    final message = imipReply(
      invitation,
      Response.accepted,
      from: 'me@icloud.example',
      now: now,
      inReplyTo: '<a@x>',
      references: ['<r@x>', '<a@x>'],
    );
    expect(message.inReplyTo, '<a@x>');
    expect(message.references, ['<r@x>', '<a@x>']);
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

  test('a German decline reads as Outlook writes it, apart from a '
      'cancellation', () {
    final message = imipReply(
      invitation,
      Response.declined,
      from: 'me@icloud.example',
      now: now,
      locale: TimeLocale.de,
    );
    expect(message.subject, 'Abgelehnt: Roadmap');
    expect(
      message.text,
      startsWith('me@icloud.example hat abgelehnt: Roadmap'),
    );
  });

  test('a cancellation names the attendee, raises SEQUENCE and keeps the '
      'series rule', () {
    final calendar = IcalComponent.parse(
      'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:plan-1\r\n'
      'SEQUENCE:2\r\nSUMMARY:Plan\r\n'
      'DTSTART;TZID=Europe/Berlin:20261203T180000\r\n'
      'DTEND;TZID=Europe/Berlin:20261203T183000\r\n'
      'RRULE:FREQ=WEEKLY;COUNT=4\r\nORGANIZER:mailto:me@example.org\r\n'
      'ATTENDEE;PARTSTAT=ACCEPTED:mailto:ann@example.com\r\n'
      'END:VEVENT\r\nEND:VCALENDAR\r\n',
    );
    final message = imipCancel(
      calendar.components.single,
      calendar,
      from: 'me@example.org',
      to: 'ann@example.com',
      now: now,
    );
    expect(message.subject, 'Cancelled: Plan');
    expect(message.text, 'Cancelled: Plan\nThursday, December 3 · 17:00 UTC');
    expect(message.calendarMethod, 'CANCEL');
    final ics = IcalComponent.parse(message.calendar!);
    expect(ics.text('METHOD'), 'CANCEL');
    final event = ics.components.single;
    expect(event.text('UID'), 'plan-1');
    expect(event.text('SEQUENCE'), '3');
    expect(event.text('STATUS'), 'CANCELLED');
    expect(event.property('DTSTART')!.value, '20261203T180000');
    expect(event.property('DTSTART')!.params['TZID'], 'Europe/Berlin');
    expect(event.text('RRULE'), 'FREQ=WEEKLY;COUNT=4');
    expect(event.text('ORGANIZER'), 'mailto:me@example.org');
    expect(
      [for (final a in event.all('ATTENDEE')) a.value],
      ['mailto:ann@example.com'],
    );
    final german = imipCancel(
      calendar.components.single,
      calendar,
      from: 'me@example.org',
      to: 'ann@example.com',
      now: now,
      locale: TimeLocale.de,
    );
    expect(german.subject, 'Abgesagt: Plan');
  });
}
