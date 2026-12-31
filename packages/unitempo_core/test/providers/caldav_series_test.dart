// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'caldav_test.dart' show FakeServer;

const _path = '/dav/me/work/plan.ics';
final _id = '${Uri.encodeComponent('/dav/me/work/')}/plan.ics';

const _series =
    'BEGIN:VCALENDAR\r\nVERSION:2.0\r\n'
    'BEGIN:VEVENT\r\nUID:plan\r\nSEQUENCE:1\r\nSUMMARY:Planning\r\n'
    'DTSTART;TZID=America/Chicago:20261207T190000\r\n'
    'DTEND;TZID=America/Chicago:20261207T200000\r\n'
    'RRULE:FREQ=WEEKLY;BYDAY=MO\r\n'
    'EXDATE;TZID=America/Chicago:20261214T190000\r\n'
    'ORGANIZER:mailto:me@example.org\r\n'
    'ATTENDEE;PARTSTAT=ACCEPTED;ROLE=CHAIR:mailto:me@example.org\r\n'
    'ATTENDEE;PARTSTAT=ACCEPTED:mailto:ann@example.com\r\n'
    'END:VEVENT\r\n'
    'BEGIN:VEVENT\r\nUID:plan\r\n'
    'RECURRENCE-ID;TZID=America/Chicago:20261221T190000\r\n'
    'SEQUENCE:1\r\nSUMMARY:Planning\r\n'
    'DTSTART;TZID=America/Chicago:20261221T200000\r\n'
    'DTEND;TZID=America/Chicago:20261221T210000\r\n'
    'ORGANIZER:mailto:me@example.org\r\n'
    'ATTENDEE;PARTSTAT=ACCEPTED;ROLE=CHAIR:mailto:me@example.org\r\n'
    'ATTENDEE;PARTSTAT=ACCEPTED:mailto:ann@example.com\r\n'
    'END:VEVENT\r\n'
    'BEGIN:VEVENT\r\nUID:plan\r\n'
    'RECURRENCE-ID;TZID=America/Chicago:20261228T190000\r\n'
    'SEQUENCE:1\r\nSUMMARY:Year-end planning\r\n'
    'DTSTART;TZID=America/Chicago:20261228T190000\r\n'
    'DTEND;TZID=America/Chicago:20261228T200000\r\n'
    'ORGANIZER:mailto:me@example.org\r\n'
    'ATTENDEE;PARTSTAT=ACCEPTED;ROLE=CHAIR:mailto:me@example.org\r\n'
    'ATTENDEE;PARTSTAT=ACCEPTED:mailto:ann@example.com\r\n'
    'END:VEVENT\r\nEND:VCALENDAR\r\n';

void main() {
  late FakeServer server;
  late CalDavCalendarProvider caldav;
  setUp(() {
    server = FakeServer(schedules: true)..stored[_path] = _series;
    caldav = server.provider();
  });

  IcalComponent stored() => IcalComponent.parse(server.stored[_path]!);
  IcalComponent master() => stored().components.firstWhere(
    (c) => c.name == 'VEVENT' && c.property('RECURRENCE-ID') == null,
  );
  List<IcalComponent> overrides() => [
    for (final c in stored().components)
      if (c.name == 'VEVENT' && c.property('RECURRENCE-ID') != null) c,
  ];
  List<String> attendees(IcalComponent e) => [
    for (final a in e.all('ATTENDEE')) icalAddress(a),
  ];

  test('a zoned series reads with its zone, UTC weekdays, cancelled and '
      'changed occurrences', () async {
    final rule = await caldav.seriesRule(_id);
    expect(rule.zone, 'America/Chicago');
    expect(rule.startUtc, DateTime.utc(2026, 12, 8, 1));
    expect(rule.recurrence!.weekdays, {DateTime.tuesday});
    expect(rule.cancelled, {DateTime.utc(2026, 12, 15, 1)});
    expect(rule.changed, {
      DateTime.utc(2026, 12, 22, 1),
      DateTime.utc(2026, 12, 29, 1),
    });
  });

  final renamed = EventContent(
    title: 'Planning, renamed',
    startUtc: DateTime.utc(2026, 12, 8, 1),
    endUtc: DateTime.utc(2026, 12, 8, 2),
    attendeeEmails: const ['ann@example.com', 'bo@example.com'],
  );

  test('a content edit leaves the times, rule and zone as they were, and '
      'reaches each changed occurrence where it had not changed', () async {
    final before = master();
    await caldav.updateSeries(_id, SeriesEdit.content(renamed));
    final after = master();
    expect(after.text('SUMMARY'), 'Planning, renamed');
    for (final name in ['DTSTART', 'DTEND', 'RRULE', 'EXDATE']) {
      expect(
        after.property(name)!.encode(),
        before.property(name)!.encode(),
        reason: name,
      );
    }
    expect(attendees(after), contains('bo@example.com'));
    final [moved, retitled] = overrides();
    expect(moved.text('SUMMARY'), 'Planning, renamed');
    expect(attendees(moved), contains('bo@example.com'));
    expect(moved.property('DTSTART')!.value, '20261221T200000');
    expect(retitled.text('SUMMARY'), 'Year-end planning');
    expect(attendees(retitled), contains('bo@example.com'));
  });

  test('a retimed edit writes UTC times and rule, and drops the cancelled '
      'and changed occurrences for the store to cancel again', () async {
    final later = EventContent(
      title: 'Planning',
      startUtc: DateTime.utc(2026, 12, 8, 2),
      endUtc: DateTime.utc(2026, 12, 8, 3),
      attendeeEmails: const ['ann@example.com'],
    );
    await caldav.updateSeries(
      _id,
      SeriesEdit.retimed(
        later,
        recurrence: UtcRecurrence(
          frequency: RecurrenceFrequency.weekly,
          weekdays: {DateTime.tuesday},
        ),
      ),
    );
    final after = master();
    expect(after.property('DTSTART')!.encode(), 'DTSTART:20261208T020000Z');
    expect(after.property('DTEND')!.encode(), 'DTEND:20261208T030000Z');
    expect(after.text('RRULE'), 'FREQ=WEEKLY;INTERVAL=1;BYDAY=TU');
    expect(after.property('EXDATE'), isNull);
    expect(after.text('SEQUENCE'), '2');
    expect(overrides(), isEmpty);
  });

  test('a cancelled override counts as cancelled, not changed', () async {
    server.stored[_path] = _series.replaceFirst(
      'SUMMARY:Year-end planning',
      'STATUS:CANCELLED\r\nSUMMARY:Year-end planning',
    );
    final rule = await caldav.seriesRule(_id);
    expect(rule.cancelled, {
      DateTime.utc(2026, 12, 15, 1),
      DateTime.utc(2026, 12, 29, 1),
    });
    expect(rule.changed, {DateTime.utc(2026, 12, 22, 1)});
  });

  test('a retime moves the extra dates of a series with the start', () async {
    server.stored[_path] =
        'BEGIN:VCALENDAR\r\nVERSION:2.0\r\n'
        'BEGIN:VEVENT\r\nUID:plan\r\nSUMMARY:Planning\r\n'
        'DTSTART:20261207T150000Z\r\nDTEND:20261207T160000Z\r\n'
        'RRULE:FREQ=MONTHLY;COUNT=3\r\n'
        'RDATE:20261210T150000Z,20261211T170000Z\r\n'
        'RDATE;TZID=America/Chicago:20261214T090000\r\n'
        'END:VEVENT\r\nEND:VCALENDAR\r\n';
    await caldav.updateSeries(
      _id,
      SeriesEdit.retimed(
        EventContent(
          title: 'Planning',
          startUtc: DateTime.utc(2026, 12, 7, 16, 30),
          endUtc: DateTime.utc(2026, 12, 7, 17, 30),
        ),
      ),
    );
    expect(
      [for (final p in master().all('RDATE')) p.encode()],
      ['RDATE:20261210T163000Z,20261211T183000Z,20261214T163000Z'],
    );
    expect(master().text('RRULE'), 'FREQ=MONTHLY;COUNT=3');
  });

  test('one occurrence is edited on its own as an override', () async {
    final before = master().encode();
    await caldav.updateEvent(
      '$_id@20270105T010000Z',
      EventContent(
        title: 'Planning, late',
        startUtc: DateTime.utc(2027, 1, 5, 2),
        endUtc: DateTime.utc(2027, 1, 5, 3),
        attendeeEmails: const ['ann@example.com'],
      ),
    );
    expect(master().encode(), before);
    final added = overrides().singleWhere(
      (o) =>
          icalInstant(o.property('RECURRENCE-ID')!, stored()) ==
          DateTime.utc(2027, 1, 5, 1),
    );
    expect(added.text('SUMMARY'), 'Planning, late');
    expect(added.property('DTSTART')!.encode(), 'DTSTART:20270105T020000Z');
    expect(added.text('SEQUENCE'), '2');
    expect(added.property('RRULE'), isNull);
  });

  test('cPanel takes no attendees on a series edit', () async {
    final cpanel = FakeServer(schedules: true, product: 'cPanel')
      ..stored[_path] = _series;
    await expectLater(
      cpanel.provider().updateSeries(_id, SeriesEdit.content(renamed)),
      throwsA(isA<ProviderException>()),
    );
  });
}
