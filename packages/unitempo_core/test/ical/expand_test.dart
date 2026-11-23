// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

IcalComponent _calendar(List<List<String>> events) => IcalComponent.parse(
  [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    for (final e in events) ...['BEGIN:VEVENT', ...e, 'END:VEVENT'],
    'END:VCALENDAR',
    '',
  ].join('\r\n'),
);

List<DateTime> _starts(IcalComponent calendar, DateTime from, DateTime to) => [
  for (final o in expandEvents(calendar, from, to)) o.startUtc,
];

void main() {
  test('a weekly series keeps its wall clock across daylight saving', () {
    final calendar = _calendar([
      [
        'UID:w',
        'DTSTART;TZID=America/Chicago:20261019T090000',
        'DTEND;TZID=America/Chicago:20261019T093000',
        'RRULE:FREQ=WEEKLY;COUNT=4',
      ],
    ]);
    final occurrences = expandEvents(
      calendar,
      DateTime.utc(2026, 10, 1),
      DateTime.utc(2026, 12, 1),
    );
    expect(
      [for (final o in occurrences) o.startUtc],
      [
        DateTime.utc(2026, 10, 19, 14),
        DateTime.utc(2026, 10, 26, 14),
        DateTime.utc(2026, 11, 2, 15),
        DateTime.utc(2026, 11, 9, 15),
      ],
    );
    expect(occurrences.first.endUtc, DateTime.utc(2026, 10, 19, 14, 30));
    expect(occurrences[2].recurrenceId, DateTime.utc(2026, 11, 2, 15));
    expect(occurrences.first.event.text('UID'), 'w');
  });

  test('a monthly series in its zone, less an exception, with a moved '
      'occurrence', () {
    final calendar = _calendar([
      [
        'UID:m',
        'SUMMARY:Board',
        'DTSTART;TZID=Europe/Berlin:20261013T100000',
        'DTEND;TZID=Europe/Berlin:20261013T110000',
        'RRULE:FREQ=MONTHLY;BYDAY=2TU;COUNT=5',
        'EXDATE;TZID=Europe/Berlin:20261110T100000',
      ],
      [
        'UID:m',
        'SUMMARY:Board, moved',
        'RECURRENCE-ID;TZID=Europe/Berlin:20261208T100000',
        'DTSTART;TZID=Europe/Berlin:20261209T150000',
        'DTEND;TZID=Europe/Berlin:20261209T160000',
      ],
    ]);
    final occurrences = expandEvents(
      calendar,
      DateTime.utc(2026, 10, 1),
      DateTime.utc(2027, 3, 1),
    );
    expect(
      [for (final o in occurrences) (o.startUtc, o.event.text('SUMMARY'))],
      [
        (DateTime.utc(2026, 10, 13, 8), 'Board'),
        (DateTime.utc(2026, 12, 9, 14), 'Board, moved'),
        (DateTime.utc(2027, 1, 12, 9), 'Board'),
        (DateTime.utc(2027, 2, 9, 9), 'Board'),
      ],
    );
    expect(occurrences[1].recurrenceId, DateTime.utc(2026, 12, 8, 9));
  });

  test('UNTIL in UTC ends a series held in its zone', () {
    final calendar = _calendar([
      [
        'UID:u',
        'DTSTART;TZID=America/Chicago:20261201T180000',
        'DTEND;TZID=America/Chicago:20261201T190000',
        'RRULE:FREQ=DAILY;UNTIL=20261203T235959Z',
      ],
    ]);
    expect(_starts(calendar, DateTime.utc(2026, 11, 1), DateTime.utc(2027)), [
      DateTime.utc(2026, 12, 2),
      DateTime.utc(2026, 12, 3),
    ]);
  });

  test('a yearly all-day event lands on its UTC days', () {
    final calendar = _calendar([
      [
        'UID:y',
        'DTSTART;VALUE=DATE:20241225',
        'DTEND;VALUE=DATE:20241226',
        'RRULE:FREQ=YEARLY',
      ],
    ]);
    final occurrences = expandEvents(
      calendar,
      DateTime.utc(2026, 1, 1),
      DateTime.utc(2028, 1, 1),
    );
    expect(
      [for (final o in occurrences) (o.startUtc, o.endUtc)],
      [
        (DateTime.utc(2026, 12, 25), DateTime.utc(2026, 12, 26)),
        (DateTime.utc(2027, 12, 25), DateTime.utc(2027, 12, 26)),
      ],
    );
  });

  test('RDATE adds occurrences; only those in the window are given', () {
    final calendar = _calendar([
      [
        'UID:r',
        'DTSTART:20261201T150000Z',
        'DTEND:20261201T160000Z',
        'RRULE:FREQ=WEEKLY;COUNT=2',
        'RDATE:20261204T150000Z,20261220T150000Z',
      ],
      ['UID:one', 'DTSTART:20261205T150000Z', 'DTEND:20261205T160000Z'],
      ['UID:before', 'DTSTART:20261101T150000Z', 'DTEND:20261101T160000Z'],
    ]);
    expect(
      _starts(calendar, DateTime.utc(2026, 12, 2), DateTime.utc(2026, 12, 15)),
      [
        DateTime.utc(2026, 12, 4, 15),
        DateTime.utc(2026, 12, 5, 15),
        DateTime.utc(2026, 12, 8, 15),
      ],
    );
  });

  test('an event without a series is one occurrence with no RECURRENCE-ID', () {
    final calendar = _calendar([
      ['UID:one', 'DTSTART:20261205T150000Z', 'DTEND:20261205T160000Z'],
    ]);
    final occurrence = expandEvents(
      calendar,
      DateTime.utc(2026, 12),
      DateTime.utc(2027),
    ).single;
    expect(occurrence.recurrenceId, isNull);
    expect(occurrence.endUtc, DateTime.utc(2026, 12, 5, 16));
  });
}
