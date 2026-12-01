// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

String _file(
  String method,
  List<String> event, {
  List<String> extra = const [],
}) => [
  'BEGIN:VCALENDAR',
  'VERSION:2.0',
  'PRODID:-//Google Inc//Google Calendar 70.9054//EN',
  'METHOD:$method',
  'BEGIN:VTIMEZONE',
  'TZID:America/Chicago',
  'BEGIN:STANDARD',
  'DTSTART:19701101T020000',
  'TZOFFSETFROM:-0500',
  'TZOFFSETTO:-0600',
  'END:STANDARD',
  'END:VTIMEZONE',
  'BEGIN:VEVENT',
  ...event,
  'END:VEVENT',
  ...extra,
  'END:VCALENDAR',
  '',
].join('\r\n');

const _event = [
  'UID:k65@google.com',
  'SEQUENCE:2',
  'SUMMARY:Roadmap',
  'DTSTART;TZID=America/Chicago:20261204T090000',
  'DTEND;TZID=America/Chicago:20261204T093000',
  'ORGANIZER;CN=Troop:mailto:troop@gmail.example',
  'ATTENDEE;CN=Me;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:mailto:Me@Example.org',
  'ATTENDEE;PARTSTAT=ACCEPTED:mailto:maria@example.com',
  'LOCATION:Room 4',
];

void main() {
  test('an invitation file is read in UTC, with its people', () {
    final invitation = ReceivedInvitation.parse(_file('REQUEST', _event));
    expect(invitation.method, InvitationMethod.request);
    expect(invitation.uid, 'k65@google.com');
    expect(invitation.sequence, 2);
    expect(invitation.title, 'Roadmap');
    expect(invitation.startUtc, DateTime.utc(2026, 12, 4, 15));
    expect(invitation.endUtc, DateTime.utc(2026, 12, 4, 15, 30));
    expect(invitation.organizer, 'troop@gmail.example');
    expect(invitation.location, 'Room 4');
    expect(invitation.repeats, isFalse);
    expect(invitation.recurrenceId, isNull);
    expect(
      [for (final a in invitation.attendees) (a.email, a.status)],
      [
        ('me@example.org', AttendeeStatus.needsAction),
        ('maria@example.com', AttendeeStatus.accepted),
      ],
    );
  });

  test('the invited address is the first attendee that is the user\'s', () {
    final invitation = ReceivedInvitation.parse(_file('REQUEST', _event));
    expect(
      invitation.invitedAddress(['other@example.org', 'ME@example.org']),
      'me@example.org',
    );
    expect(invitation.invitedAddress(['other@example.org']), isNull);
    final mail = invitation.mailInvitation('me@example.org');
    expect(mail.uid, 'k65@google.com');
    expect(mail.sequence, 2);
    expect(mail.organizer, 'troop@gmail.example');
    expect(mail.startUtc, DateTime.utc(2026, 12, 4, 15));
    expect(mail.invitedAddress, 'me@example.org');
  });

  test('an empty location or description is none', () {
    final invitation = ReceivedInvitation.parse(
      _file('REQUEST', [
        ..._event.where((l) => !l.startsWith('LOCATION')),
        'LOCATION:',
        'DESCRIPTION:',
      ]),
    );
    expect(invitation.location, isNull);
    expect(invitation.description, isNull);
  });

  test('a series is marked as repeating; a cancellation is read', () {
    final series = ReceivedInvitation.parse(
      _file('REQUEST', [..._event, 'RRULE:FREQ=WEEKLY;COUNT=4']),
    );
    expect(series.repeats, isTrue);
    final cancel = ReceivedInvitation.parse(
      _file('CANCEL', [..._event, 'STATUS:CANCELLED']),
    );
    expect(cancel.method, InvitationMethod.cancel);
  });

  test('an update to one occurrence names it', () {
    final one = ReceivedInvitation.parse(
      _file('REQUEST', [..._event, 'RECURRENCE-ID:20261211T150000Z']),
    );
    expect(one.recurrenceId, DateTime.utc(2026, 12, 11, 15));
    expect(one.mailInvitation('me@example.org').recurrenceId, isNotNull);
  });

  test('an occurrence folds into its series, replacing an earlier one', () {
    final series = ReceivedInvitation.parse(
      _file('REQUEST', [..._event, 'RRULE:FREQ=WEEKLY;COUNT=4']),
    );
    final moved = ReceivedInvitation.parse(
      _file('REQUEST', [
        ..._event.where((l) => !l.startsWith('DTSTART')),
        'RECURRENCE-ID:20261211T150000Z',
        'DTSTART:20261211T160000Z',
      ]),
    );
    final cancelled = ReceivedInvitation.parse(
      _file('CANCEL', [
        ..._event.where((l) => !l.startsWith('SEQUENCE')),
        'SEQUENCE:3',
        'RECURRENCE-ID:20261211T150000Z',
      ]),
    );
    final once = series.withOccurrence(moved);
    expect(once.repeats, isTrue);
    expect(once.method, InvitationMethod.request);
    expect(once.uid, series.uid);
    final twice = once.withOccurrence(cancelled);
    final occurrences = [
      for (final c in twice.calendar.components)
        if (c.name == 'VEVENT' && c.property('RECURRENCE-ID') != null) c,
    ];
    expect(occurrences.single.text('STATUS'), 'CANCELLED');
    expect(twice.sequence, 2);
    expect(ReceivedInvitation.parse(twice.encode()).repeats, isTrue);
  });

  test('a PUBLISH file reads as an event', () {
    final event = ReceivedInvitation.parse(_file('PUBLISH', _event));
    expect(event.method, InvitationMethod.publish);
    expect(event.title, 'Roadmap');
    expect(event.startUtc, DateTime.utc(2026, 12, 4, 15));
  });

  test('a file without METHOD reads as an event', () {
    final source = _file(
      'PUBLISH',
      _event,
    ).replaceFirst('METHOD:PUBLISH\r\n', '');
    expect(source, isNot(contains('METHOD')));
    expect(ReceivedInvitation.parse(source).method, InvitationMethod.publish);
    expect(ReceivedInvitation.eventsOf(source), hasLength(1));
  });

  test('a REPLY is still refused', () {
    expect(
      () => ReceivedInvitation.parse(_file('REPLY', _event)),
      throwsFormatException,
    );
    expect(
      () => ReceivedInvitation.eventsOf(_file('REPLY', _event)),
      throwsFormatException,
    );
    expect(
      () => ReceivedInvitation.eventsOf(_file('REQUEST', _event)),
      throwsFormatException,
    );
  });

  test('eventsOf splits a shared calendar file by UID', () {
    String vevent(List<String> lines) =>
        ['BEGIN:VEVENT', ...lines, 'END:VEVENT'].join('\r\n');
    final source = [
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      vevent([
        'UID:a@example.com',
        'SUMMARY:Series',
        'DTSTART:20261204T150000Z',
        'RRULE:FREQ=WEEKLY',
      ]),
      vevent([
        'UID:b@example.com',
        'SUMMARY:Lunch',
        'DTSTART:20261205T120000Z',
      ]),
      vevent([
        'UID:a@example.com',
        'SUMMARY:Series moved',
        'RECURRENCE-ID:20261211T150000Z',
        'DTSTART:20261211T160000Z',
      ]),
      vevent(['SUMMARY:No id', 'DTSTART:20261206T120000Z']),
      'END:VCALENDAR',
      '',
    ].join('\r\n');
    final events = ReceivedInvitation.eventsOf(source);
    expect(events.map((e) => e.title), ['Series', 'Lunch', 'No id']);
    expect(events.every((e) => e.method == InvitationMethod.publish), isTrue);
    expect(events.first.repeats, isTrue);
    expect(
      events.first.calendar.components.where((c) => c.name == 'VEVENT'),
      hasLength(2),
    );
    expect(events.last.uid, isNotEmpty);
    expect(ReceivedInvitation.eventsOf(source).last.uid, events.last.uid);
  });

  test('an event with no DTEND reads its end as ReceivedInvitation.endUtc '
      'does', () {
    final source = _file(
      'PUBLISH',
      _event.where((l) => !l.startsWith('DTEND')).toList(),
    );
    final event = ReceivedInvitation.eventsOf(source).single;
    expect(event.endUtc, DateTime.utc(2026, 12, 4, 16));
    expect(
      event.calendar.components
          .firstWhere((c) => c.name == 'VEVENT')
          .property('DTEND'),
      isNull,
    );
  });

  test('an all-day event keeps its dates', () {
    final source = _file('PUBLISH', [
      'UID:day@example.com',
      'SUMMARY:Fair',
      'DTSTART;VALUE=DATE:20261204',
      'DTEND;VALUE=DATE:20261206',
    ]);
    final event = ReceivedInvitation.eventsOf(source).single;
    expect(event.allDay, isTrue);
    expect(event.startUtc, DateTime.utc(2026, 12, 4));
    expect(event.endUtc, DateTime.utc(2026, 12, 6));
  });

  test('an event with a DURATION ends after it', () {
    final source = _file('PUBLISH', [
      ..._event.where((l) => !l.startsWith('DTEND')),
      'DURATION:PT90M',
    ]);
    expect(
      ReceivedInvitation.eventsOf(source).single.endUtc,
      DateTime.utc(2026, 12, 4, 16, 30),
    );
  });

  test('eventsOf reads a file of hundreds of events', () {
    final source = [
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      for (var i = 0; i < 400; i++) ...[
        'BEGIN:VEVENT',
        'UID:e$i@example.com',
        'SUMMARY:Event $i',
        'DTSTART:20261204T150000Z',
        'END:VEVENT',
      ],
      'END:VCALENDAR',
      '',
    ].join('\r\n');
    final events = ReceivedInvitation.eventsOf(source);
    expect(events, hasLength(400));
    expect(events.last.title, 'Event 399');
  });

  test('eventsOf leaves out an event it cannot read', () {
    String vevent(List<String> lines) =>
        ['BEGIN:VEVENT', ...lines, 'END:VEVENT'].join('\r\n');
    String calendar(List<String> events) =>
        ['BEGIN:VCALENDAR', ...events, 'END:VCALENDAR', ''].join('\r\n');
    final source = calendar([
      vevent(['UID:a@example.com', 'SUMMARY:A', 'DTSTART:20261204T150000Z']),
      vevent(['UID:a@example.com', 'RECURRENCE-ID:20261211T150000Z']),
      vevent(['UID:b@example.com', 'SUMMARY:B']),
      vevent(['UID:c@example.com', 'SUMMARY:C', 'DTSTART:2026']),
    ]);
    final events = ReceivedInvitation.eventsOf(source);
    expect(events.map((e) => e.title), ['A']);
    expect(
      events.single.calendar.components.where((c) => c.name == 'VEVENT'),
      hasLength(1),
    );
    expect(
      () => ReceivedInvitation.eventsOf(
        calendar([
          vevent(['UID:b@example.com', 'SUMMARY:B']),
        ]),
      ),
      throwsFormatException,
    );
  });

  test('a file that is no invitation is refused', () {
    expect(
      () => ReceivedInvitation.parse('BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n'),
      throwsFormatException,
    );
    expect(() => ReceivedInvitation.parse('hello'), throwsFormatException);
  });

  test('an invitation whose times cannot be read is refused', () {
    for (final (name, broken) in [
      ('DTSTART', 'DTSTART:2026'),
      ('DTEND', 'DTEND;TZID=America/Chicago:20261204T09'),
    ]) {
      expect(
        () => ReceivedInvitation.parse(
          _file('REQUEST', [
            for (final line in _event) line.startsWith(name) ? broken : line,
          ]),
        ),
        throwsFormatException,
        reason: name,
      );
    }
    expect(
      () => ReceivedInvitation.parse(
        _file('REQUEST', [..._event, 'RECURRENCE-ID:']),
      ),
      throwsFormatException,
    );
  });

  test('it encodes to what it read', () {
    final source = _file('REQUEST', _event);
    expect(
      ReceivedInvitation.parse(source).encode(),
      IcalComponent.parse(source).encode(),
    );
  });

  test('eventsOf keeps only the time zones of the file beside each event', () {
    final source = _file(
      'PUBLISH',
      _event,
      extra: ['BEGIN:VTODO', 'UID:todo@example.com', 'END:VTODO'],
    );
    final stored = ReceivedInvitation.eventsOf(source).single.encode();
    expect(stored, isNot(contains('VTODO')));
    expect(stored, contains('BEGIN:VTIMEZONE'));
    expect(stored, contains('BEGIN:VEVENT'));
  });

  test('eventsOf leaves out an event with a malformed DURATION', () {
    final source = [
      'BEGIN:VCALENDAR',
      'BEGIN:VEVENT',
      'UID:a@example.com',
      'DTSTART:20261204T150000Z',
      'DURATION:soon',
      'END:VEVENT',
      'BEGIN:VEVENT',
      'UID:b@example.com',
      'SUMMARY:B',
      'DTSTART:20261204T150000Z',
      'DURATION:PT2H',
      'END:VEVENT',
      'END:VCALENDAR',
      '',
    ].join('\r\n');
    final events = ReceivedInvitation.eventsOf(source);
    expect(events.map((e) => e.uid), ['b@example.com']);
    expect(events.single.endUtc, DateTime.utc(2026, 12, 4, 17));
  });

  test('eventsOf leaves out an event whose DURATION has no component', () {
    for (final empty in ['P', 'PT', '+P', '-PT', 'P1DT']) {
      final source = [
        'BEGIN:VCALENDAR',
        'BEGIN:VEVENT',
        'UID:a@example.com',
        'DTSTART:20261204T150000Z',
        'DURATION:$empty',
        'END:VEVENT',
        'END:VCALENDAR',
        '',
      ].join('\r\n');
      expect(
        () => ReceivedInvitation.eventsOf(source),
        throwsFormatException,
        reason: empty,
      );
    }
  });
}
