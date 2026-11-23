// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

const _sample =
    'BEGIN:VCALENDAR\r\n'
    'VERSION:2.0\r\n'
    'PRODID:-//Apple Inc.//iPhone OS 26.1//EN\r\n'
    'BEGIN:VTIMEZONE\r\n'
    'TZID:Central Standard Time\r\n'
    'BEGIN:STANDARD\r\n'
    'DTSTART:16010101T020000\r\n'
    'TZOFFSETFROM:-0500\r\n'
    'TZOFFSETTO:-0600\r\n'
    'END:STANDARD\r\n'
    'BEGIN:DAYLIGHT\r\n'
    'DTSTART:16010101T020000\r\n'
    'TZOFFSETFROM:-0600\r\n'
    'TZOFFSETTO:-0500\r\n'
    'END:DAYLIGHT\r\n'
    'END:VTIMEZONE\r\n'
    'BEGIN:VEVENT\r\n'
    'UID:abc-123\r\n'
    'SUMMARY:Planning\\, round two\\; bring notes\\nand coffee\r\n'
    'DTSTART;TZID=America/Chicago:20261206T090000\r\n'
    'DTEND;TZID=Central Standard Time:20261206T100000\r\n'
    'ORGANIZER;CN="Doe, Jane";EMAIL=jane@example.com:mailto:jane@example.com\r\n'
    'ATTENDEE;CN=David;PARTSTAT=NEEDS-ACTION;ROLE=REQ-PARTICIPANT;RSVP=TRUE;SCHEDULE-AGENT=NONE;X-NUM-GU\r\n'
    ' ESTS=0:mailto:david@example.com\r\n'
    'X-APPLE-TRAVEL-ADVISORY-BEHAVIOR:AUTOMATIC\r\n'
    'BEGIN:VALARM\r\n'
    'ACTION:DISPLAY\r\n'
    'TRIGGER:-PT15M\r\n'
    'END:VALARM\r\n'
    'END:VEVENT\r\n'
    'END:VCALENDAR\r\n';

void main() {
  final calendar = IcalComponent.parse(_sample);
  final event = calendar.components.last;

  test('components nest, lines unfold, parameters unquote', () {
    expect(calendar.name, 'VCALENDAR');
    expect(
      [for (final c in calendar.components) c.name],
      ['VTIMEZONE', 'VEVENT'],
    );
    expect(event.components.single.name, 'VALARM');
    final attendee = event.property('ATTENDEE')!;
    expect(attendee.value, 'mailto:david@example.com');
    expect(attendee.params['X-NUM-GUESTS'], '0');
    expect(attendee.params['SCHEDULE-AGENT'], 'NONE');
    expect(event.property('ORGANIZER')!.params['CN'], 'Doe, Jane');
  });

  test('text values unescape', () {
    expect(
      event.text('SUMMARY'),
      'Planning, round two; bring notes\nand coffee',
    );
  });

  test(
    'times: named zone, an unknown name through its VTIMEZONE, UTC, dates',
    () {
      expect(
        icalInstant(event.property('DTSTART')!, calendar),
        DateTime.utc(2026, 12, 6, 15),
      );
      expect(
        icalInstant(event.property('DTEND')!, calendar),
        DateTime.utc(2026, 12, 6, 16),
      );
      final utc = IcalProperty('DTSTART', const {}, '20261203T160000Z');
      expect(icalInstant(utc, calendar), DateTime.utc(2026, 12, 3, 16));
      final date = IcalProperty('DTSTART', const {'VALUE': 'DATE'}, '20261126');
      expect(isIcalDate(date), isTrue);
      expect(icalInstant(date, calendar), DateTime.utc(2026, 11, 26));
      expect(icalUtc(DateTime.utc(2026, 12, 3, 16, 5)), '20261203T160500Z');
    },
  );

  test('an untouched calendar encodes to the same lines', () {
    expect(IcalComponent.parse(calendar.encode()).encode(), calendar.encode());
    expect(
      calendar.encode(),
      contains('X-APPLE-TRAVEL-ADVISORY-BEHAVIOR:AUTOMATIC\r\n'),
    );
    expect(calendar.encode(), contains('CN="Doe, Jane"'));
    expect(calendar.encode(), contains('TRIGGER:-PT15M\r\n'));
  });

  test('writing escapes text and folds long lines at 75 octets', () {
    final e = IcalComponent('VEVENT')
      ..setText('SUMMARY', 'Sync; then lunch, maybe')
      ..setText('DESCRIPTION', 'Scheduled für 15:00 UTC. ' * 6);
    final encoded = e.encode();
    expect(encoded, contains(r'SUMMARY:Sync\; then lunch\, maybe'));
    for (final line in encoded.split('\r\n')) {
      expect(line.codeUnits.length, lessThanOrEqualTo(75));
    }
    expect(
      IcalComponent.parse(encoded).text('DESCRIPTION'),
      'Scheduled für 15:00 UTC. ' * 6,
    );
  });

  test('properties are replaced and removed in place', () {
    final e = IcalComponent.parse(_sample).components.last
      ..setText('SUMMARY', 'Moved')
      ..set('DTSTART', icalUtc(DateTime.utc(2026, 12, 6, 16)))
      ..removeAll('X-APPLE-TRAVEL-ADVISORY-BEHAVIOR');
    expect(e.text('SUMMARY'), 'Moved');
    expect(e.property('DTSTART')!.params, isEmpty);
    expect(e.property('DTSTART')!.value, '20261206T160000Z');
    expect(e.properties.indexWhere((p) => p.name == 'SUMMARY'), 1);
    expect(e.property('X-APPLE-TRAVEL-ADVISORY-BEHAVIOR'), isNull);
  });
}
