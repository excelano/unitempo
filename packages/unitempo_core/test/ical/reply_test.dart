// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// An acceptance as Exchange sends it: no ORGANIZER, the time in a UTC
/// zone of its own, the attendee folded over two lines.
const exchangeAcceptance = '''BEGIN:VCALENDAR
METHOD:REPLY
PRODID:Microsoft Exchange Server 2010
VERSION:2.0
BEGIN:VTIMEZONE
TZID:UTC
BEGIN:STANDARD
DTSTART:16010101T000000
TZOFFSETFROM:+0000
TZOFFSETTO:+0000
END:STANDARD
END:VTIMEZONE
BEGIN:VEVENT
ATTENDEE;PARTSTAT=ACCEPTED;CN=Ann Example Who Has A Long Name:mailto:Ann@Exa
 mple.org
UID:plan-1
SUMMARY;LANGUAGE=en-US:Accepted: Plan
DTSTART;TZID=UTC:20261203T170000
DTEND;TZID=UTC:20261203T173000
DTSTAMP:20261123T231446Z
SEQUENCE:0
END:VEVENT
END:VCALENDAR
''';

String reply({
  String partstat = 'DECLINED',
  String attendee = 'bob@example.org',
  int sequence = 1,
  String? stamp = '20261124T100000Z',
  String? recurrenceId,
  String? start,
  String? end,
}) =>
    '''BEGIN:VCALENDAR
METHOD:REPLY
VERSION:2.0
BEGIN:VTIMEZONE
TZID:Europe/Berlin
BEGIN:STANDARD
DTSTART:19701025T030000
TZOFFSETFROM:+0200
TZOFFSETTO:+0100
RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU
END:STANDARD
END:VTIMEZONE
BEGIN:VEVENT
UID:plan-1
${recurrenceId == null ? '' : 'RECURRENCE-ID;TZID=Europe/Berlin:$recurrenceId\n'}${stamp == null ? '' : 'DTSTAMP:$stamp\n'}${start == null ? '' : 'DTSTART;TZID=Europe/Berlin:$start\n'}${end == null ? '' : 'DTEND;TZID=Europe/Berlin:$end\n'}SEQUENCE:$sequence
ORGANIZER:mailto:me@example.org
ATTENDEE;PARTSTAT=$partstat:mailto:$attendee
END:VEVENT
END:VCALENDAR
''';

CalendarEvent meeting({
  String uid = 'plan-1',
  int sequence = 1,
  DateTime? recurrenceId,
  bool answersByMailMayBeMissing = true,
}) => CalendarEvent(
  providerId: 'work/plan-1.ics',
  accountId: 'me@example.org',
  calendarId: 'work',
  uid: uid,
  sequence: sequence,
  recurrenceId: recurrenceId,
  title: 'Plan',
  startUtc: recurrenceId ?? DateTime.utc(2026, 12, 3, 16),
  endUtc: (recurrenceId ?? DateTime.utc(2026, 12, 3, 16)).add(
    const Duration(minutes: 30),
  ),
  userIsOrganizer: true,
  answersByMailMayBeMissing: answersByMailMayBeMissing,
  attendees: const [
    Attendee(email: 'ann@example.org', status: AttendeeStatus.needsAction),
    Attendee(email: 'bob@example.org', status: AttendeeStatus.accepted),
  ],
);

Map<String, AttendeeStatus> statuses(CalendarEvent e) => {
  for (final a in e.attendees) a.email: a.status,
};

void main() {
  group('a reply read from mail', () {
    test('gives the attendee, the answer, the UID, the SEQUENCE and the '
        'DTSTAMP', () {
      final [answer] = MailedAnswer.parseReply(exchangeAcceptance);
      expect(answer.uid, 'plan-1');
      expect(answer.attendee, 'ann@example.org');
      expect(answer.status, AttendeeStatus.accepted);
      expect(answer.sequence, 0);
      expect(answer.stamp, DateTime.utc(2026, 11, 23, 23, 14, 46));
      expect(answer.recurrenceId, isNull);
    });

    test('names the occurrence it answers in UTC', () {
      final [answer] = MailedAnswer.parseReply(
        reply(recurrenceId: '20261210T170000'),
      );
      expect(answer.recurrenceId, DateTime.utc(2026, 12, 10, 16));
    });

    test('is no invitation or cancellation', () {
      for (final method in ['REQUEST', 'CANCEL']) {
        expect(
          () => MailedAnswer.parseReply(
            reply().replaceFirst('METHOD:REPLY', 'METHOD:$method'),
          ),
          throwsFormatException,
        );
      }
    });
  });

  group("an answer by mail on the user's meeting", () {
    List<MailedAnswer> answers(List<String> replies) => [
      for (final r in replies) ...MailedAnswer.parseReply(r),
    ];

    test('replaces the status the calendar holds for its attendee', () {
      final shown = withMailedAnswers(
        meeting(),
        answers([
          reply(partstat: 'DECLINED'),
          reply(attendee: 'ann@example.org', partstat: 'TENTATIVE'),
        ]),
      );
      expect(statuses(shown), {
        'ann@example.org': AttendeeStatus.tentative,
        'bob@example.org': AttendeeStatus.declined,
      });
    });

    test('counts only for an attendee already on the meeting', () {
      final shown = withMailedAnswers(
        meeting(),
        answers([reply(attendee: 'eve@example.org')]),
      );
      expect(shown.attendees.map((a) => a.email), [
        'ann@example.org',
        'bob@example.org',
      ]);
    });

    test('does not stand for a meeting changed after it was given', () {
      final shown = withMailedAnswers(
        meeting(sequence: 2),
        answers([reply(sequence: 1)]),
      );
      expect(statuses(shown)['bob@example.org'], AttendeeStatus.accepted);
    });

    test('still stands for a meeting changed after it was given when the '
        'time it names is the meeting\'s time', () {
      AttendeeStatus bob(CalendarEvent meeting, String start, String end) =>
          statuses(
            withMailedAnswers(
              meeting,
              answers([reply(sequence: 1, start: start, end: end)]),
            ),
          )['bob@example.org']!;
      final moved = meeting(sequence: 2);
      expect(
        bob(moved, '20261203T170000', '20261203T173000'),
        AttendeeStatus.declined,
      );
      expect(
        bob(moved, '20261203T180000', '20261203T183000'),
        AttendeeStatus.accepted,
      );
      expect(
        bob(moved, '20261203T170000', '20261203T180000'),
        AttendeeStatus.accepted,
      );
      final tenth = DateTime.utc(2026, 12, 10, 16);
      expect(
        bob(
          meeting(sequence: 2, recurrenceId: tenth),
          '20261203T170000',
          '20261203T173000',
        ),
        AttendeeStatus.declined,
      );
      expect(
        bob(
          meeting(
            sequence: 2,
            recurrenceId: tenth.add(const Duration(hours: 1)),
          ),
          '20261203T170000',
          '20261203T173000',
        ),
        AttendeeStatus.accepted,
      );
    });

    test('leaves other meetings, and meetings whose calendar receives '
        'its answers itself', () {
      final mailed = answers([reply()]);
      expect(
        statuses(
          withMailedAnswers(meeting(uid: 'other'), mailed),
        )['bob@example.org'],
        AttendeeStatus.accepted,
      );
      expect(
        statuses(
          withMailedAnswers(meeting(answersByMailMayBeMissing: false), mailed),
        )['bob@example.org'],
        AttendeeStatus.accepted,
      );
    });

    test('is the latest of the attendee, by SEQUENCE and then DTSTAMP', () {
      final shown = withMailedAnswers(
        meeting(),
        answers([
          reply(partstat: 'TENTATIVE', sequence: 2, stamp: '20261124T090000Z'),
          reply(partstat: 'DECLINED', sequence: 2, stamp: '20261124T110000Z'),
          reply(partstat: 'ACCEPTED', sequence: 1, stamp: '20261125T090000Z'),
        ]),
      );
      expect(statuses(shown)['bob@example.org'], AttendeeStatus.declined);
    });

    test('without a DTSTAMP to tell, is the one read last, and one with a '
        'DTSTAMP is later than one without', () {
      AttendeeStatus bob(List<String> replies) => statuses(
        withMailedAnswers(meeting(), answers(replies)),
      )['bob@example.org']!;
      expect(
        bob([
          reply(partstat: 'TENTATIVE', stamp: null),
          reply(partstat: 'DECLINED', stamp: null),
        ]),
        AttendeeStatus.declined,
      );
      expect(
        bob([
          reply(partstat: 'TENTATIVE'),
          reply(partstat: 'DECLINED', stamp: null),
        ]),
        AttendeeStatus.tentative,
      );
      expect(
        bob([
          reply(partstat: 'DECLINED', stamp: null),
          reply(partstat: 'TENTATIVE'),
        ]),
        AttendeeStatus.tentative,
      );
    });

    test('for one occurrence counts there only, and one for the series '
        'counts on every occurrence', () {
      final tenth = DateTime.utc(2026, 12, 10, 16);
      final mailed = answers([
        reply(attendee: 'ann@example.org', partstat: 'ACCEPTED'),
        reply(recurrenceId: '20261210T170000', stamp: '20261125T090000Z'),
      ]);
      expect(
        statuses(withMailedAnswers(meeting(recurrenceId: tenth), mailed)),
        {
          'ann@example.org': AttendeeStatus.accepted,
          'bob@example.org': AttendeeStatus.declined,
        },
      );
      expect(
        statuses(
          withMailedAnswers(
            meeting(recurrenceId: DateTime.utc(2026, 12, 17, 16)),
            mailed,
          ),
        ),
        {
          'ann@example.org': AttendeeStatus.accepted,
          'bob@example.org': AttendeeStatus.accepted,
        },
      );
    });
  });
}
