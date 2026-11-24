// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import '../model/calendar_event.dart';
import 'ical.dart';

/// An attendee's answer to a meeting, as it comes back by mail in an
/// iCalendar file with METHOD REPLY (RFC 5546).
final class MailedAnswer {
  const MailedAnswer({
    required this.uid,
    this.recurrenceId,
    required this.attendee,
    required this.status,
    required this.sequence,
    this.stamp,
    this.start,
    this.end,
  });

  /// One answer for each event and attendee in [source]. Throws a
  /// [FormatException] for anything but a reply.
  static List<MailedAnswer> parseReply(String source) {
    final calendar = IcalComponent.parse(source);
    if (calendar.text('METHOD')?.toUpperCase() != 'REPLY') {
      throw const FormatException('not a reply');
    }
    return [
      for (final event in calendar.components)
        if (event.name == 'VEVENT' && event.text('UID') != null)
          for (final attendee in event.all('ATTENDEE'))
            MailedAnswer(
              uid: event.text('UID')!,
              recurrenceId: switch (event.property('RECURRENCE-ID')) {
                final rid? => icalInstant(rid, calendar),
                null => null,
              },
              attendee: icalAddress(attendee),
              status: switch (attendee.params['PARTSTAT']?.toUpperCase()) {
                'ACCEPTED' => AttendeeStatus.accepted,
                'TENTATIVE' => AttendeeStatus.tentative,
                'DECLINED' => AttendeeStatus.declined,
                _ => AttendeeStatus.needsAction,
              },
              sequence: int.tryParse(event.text('SEQUENCE') ?? '') ?? 0,
              stamp: _instant(event, 'DTSTAMP', calendar),
              start: _instant(event, 'DTSTART', calendar),
              end: _instant(event, 'DTEND', calendar),
            ),
    ];
  }

  final String uid;

  /// Set when the answer is for one occurrence of a series.
  final DateTime? recurrenceId;

  /// The attendee's address, lower case.
  final String attendee;
  final AttendeeStatus status;
  final int sequence;
  final DateTime? stamp;

  /// The time of the meeting the answer was given to, when the reply
  /// names it.
  final DateTime? start, end;
}

DateTime? _instant(IcalComponent event, String name, IcalComponent calendar) =>
    switch (event.property(name)) {
      final p? => icalInstant(p, calendar),
      null => null,
    };

/// [event] with the answers among [answers] that count for it: on the
/// user's meeting whose answers can come by mail, for an attendee already
/// on it, given to this occurrence or the whole series, and given to its
/// present SEQUENCE or a later one, or to an earlier one at the time the
/// meeting still has. The latest answer of each attendee, by
/// SEQUENCE and then DTSTAMP, replaces the status the calendar holds.
CalendarEvent withMailedAnswers(
  CalendarEvent event,
  Iterable<MailedAnswer> answers,
) {
  if (!event.answersByMailMayBeMissing || event.uid == null) return event;
  final latest = <String, MailedAnswer>{};
  for (final a in answers) {
    if (a.uid != event.uid ||
        (a.recurrenceId != null && a.recurrenceId != event.recurrenceId) ||
        (a.sequence < event.sequence && !_atTimeOf(a, event))) {
      continue;
    }
    final kept = latest[a.attendee];
    if (kept == null || _later(a, kept)) latest[a.attendee] = a;
  }
  if (latest.isEmpty) return event;
  return event.copyWith(
    attendees: [
      for (final a in event.attendees)
        switch (latest[a.email.toLowerCase()]) {
          final answer? => Attendee(
            email: a.email,
            name: a.name,
            status: answer.status,
          ),
          null => a,
        },
    ],
  );
}

/// Whether [a], read after [than], is the later answer: by SEQUENCE, then
/// by DTSTAMP, an answer without one counting as the earliest, and on a tie
/// the one read last.
/// Whether [a] names the time [event] has: the same start and length, or
/// for an answer to the whole series shown on one occurrence, the same
/// time of day and length.
bool _atTimeOf(MailedAnswer a, CalendarEvent event) {
  final (start, end) = (a.start, a.end);
  if (start == null) return false;
  if (end != null &&
      end.difference(start) != event.endUtc.difference(event.startUtc)) {
    return false;
  }
  if (a.recurrenceId == null && event.recurrenceId != null) {
    Duration timeOfDay(DateTime t) =>
        t.difference(DateTime.utc(t.year, t.month, t.day));
    return timeOfDay(start) == timeOfDay(event.startUtc);
  }
  return start == event.startUtc;
}

bool _later(MailedAnswer a, MailedAnswer than) {
  if (a.sequence != than.sequence) return a.sequence > than.sequence;
  final (stamp, thanStamp) = (a.stamp, than.stamp);
  if (stamp == null) return thanStamp == null;
  return thanStamp == null || !stamp.isBefore(thanStamp);
}
