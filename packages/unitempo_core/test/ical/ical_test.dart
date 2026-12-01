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

  test('a Windows zone name with no VTIMEZONE reads as its IANA zone, '
      'as iCloud returns an expanded event', () {
    final bare = IcalComponent.parse(
      'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:x\r\nEND:VEVENT\r\n'
      'END:VCALENDAR\r\n',
    );
    DateTime at(String zone, String wall) =>
        icalInstant(IcalProperty('DTSTART', {'TZID': zone}, wall), bare);
    expect(
      at('Central Standard Time', '20261202T130000'),
      DateTime.utc(2026, 12, 2, 19),
    );
    expect(
      at('Central Standard Time', '20260715T090000'),
      DateTime.utc(2026, 7, 15, 14),
    );
    expect(
      at('W. Europe Standard Time', '20260715T090000'),
      DateTime.utc(2026, 7, 15, 7),
    );
    expect(
      at('India Standard Time', '20260225T210000'),
      DateTime.utc(2026, 2, 25, 15, 30),
    );
    expect(
      at('tzone://Microsoft/Utc', '20261214T170000'),
      DateTime.utc(2026, 12, 14, 17),
    );
    expect(
      at('Greenwich Standard Time', '20261203T170000'),
      DateTime.utc(2026, 12, 3, 17),
    );
  });

  test('a zone the IANA database does not name follows its VTIMEZONE '
      'rules, daylight saving included', () {
    final outlook = IcalComponent.parse(
      'BEGIN:VCALENDAR\r\n'
      'METHOD:REQUEST\r\n'
      'BEGIN:VTIMEZONE\r\n'
      'TZID:Central Standard Time\r\n'
      'BEGIN:STANDARD\r\n'
      'DTSTART:16010101T020000\r\n'
      'TZOFFSETFROM:-0500\r\n'
      'TZOFFSETTO:-0600\r\n'
      'RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=1SU;BYMONTH=11\r\n'
      'END:STANDARD\r\n'
      'BEGIN:DAYLIGHT\r\n'
      'DTSTART:16010101T020000\r\n'
      'TZOFFSETFROM:-0600\r\n'
      'TZOFFSETTO:-0500\r\n'
      'RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=2SU;BYMONTH=3\r\n'
      'END:DAYLIGHT\r\n'
      'END:VTIMEZONE\r\n'
      'BEGIN:VTIMEZONE\r\n'
      'TZID:W. Europe Standard Time\r\n'
      'BEGIN:STANDARD\r\n'
      'DTSTART:16010101T030000\r\n'
      'TZOFFSETFROM:+0200\r\n'
      'TZOFFSETTO:+0100\r\n'
      'RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=10\r\n'
      'END:STANDARD\r\n'
      'BEGIN:DAYLIGHT\r\n'
      'DTSTART:16010101T020000\r\n'
      'TZOFFSETFROM:+0100\r\n'
      'TZOFFSETTO:+0200\r\n'
      'RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=3\r\n'
      'END:DAYLIGHT\r\n'
      'END:VTIMEZONE\r\n'
      'BEGIN:VTIMEZONE\r\n'
      'TZID:Fixed\r\n'
      'BEGIN:STANDARD\r\n'
      'DTSTART:16010101T000000\r\n'
      'TZOFFSETFROM:+0530\r\n'
      'TZOFFSETTO:+0530\r\n'
      'END:STANDARD\r\n'
      'END:VTIMEZONE\r\n'
      'END:VCALENDAR\r\n',
    );
    DateTime at(String zone, String wall) =>
        icalInstant(IcalProperty('DTSTART', {'TZID': zone}, wall), outlook);
    const central = 'Central Standard Time';
    expect(at(central, '20260715T090000'), DateTime.utc(2026, 7, 15, 14));
    expect(at(central, '20260115T090000'), DateTime.utc(2026, 1, 15, 15));
    expect(at(central, '20260307T120000'), DateTime.utc(2026, 3, 7, 18));
    expect(at(central, '20260308T120000'), DateTime.utc(2026, 3, 8, 17));
    expect(at(central, '20261031T120000'), DateTime.utc(2026, 10, 31, 17));
    expect(at(central, '20261101T120000'), DateTime.utc(2026, 11, 1, 18));
    const berlin = 'W. Europe Standard Time';
    expect(at(berlin, '20260328T120000'), DateTime.utc(2026, 3, 28, 11));
    expect(at(berlin, '20260329T120000'), DateTime.utc(2026, 3, 29, 10));
    expect(at(berlin, '20261024T120000'), DateTime.utc(2026, 10, 24, 10));
    expect(at(berlin, '20261025T120000'), DateTime.utc(2026, 10, 25, 11));
    expect(at('Fixed', '20260715T090000'), DateTime.utc(2026, 7, 15, 3, 30));
  });

  test('a malformed time is a format error', () {
    for (final value in ['', '2026', '2026120', '20261203T1']) {
      expect(
        () => icalInstant(
          IcalProperty('RECURRENCE-ID', const {}, value),
          IcalComponent('VCALENDAR'),
        ),
        throwsFormatException,
        reason: value,
      );
    }
  });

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
