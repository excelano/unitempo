// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import '../time/format.dart';

enum Response { accepted, tentative, declined }

enum AttendeeStatus { needsAction, accepted, declined, tentative }

final class Attendee {
  const Attendee({required this.email, this.name, required this.status});

  final String email;
  final String? name;
  final AttendeeStatus status;
}

final class CalendarEvent {
  CalendarEvent({
    required this.providerId,
    required this.accountId,
    required this.calendarId,
    this.seriesId,
    this.uid,
    this.sequence = 0,
    this.recurrenceId,
    required this.title,
    required this.startUtc,
    required this.endUtc,
    this.allDay = false,
    this.organizerEmail,
    required this.userIsOrganizer,
    this.userIsInvited = false,
    this.userResponse,
    this.canRespond = true,
    this.answerByMail = false,
    this.cancelled = false,
    this.pending = false,
    this.answersByMailMayBeMissing = false,
    List<Attendee> attendees = const [],
    this.location,
    this.onlineMeetingUrl,
    this.notes,
    this.notesFormatted = false,
  }) : attendees = List.unmodifiable(attendees) {
    _checkTimes(startUtc, endUtc);
    if (allDay && !(_isMidnight(startUtc) && _isMidnight(endUtc))) {
      throw ArgumentError('an all-day event runs from 00:00 UTC to 00:00 UTC');
    }
  }

  final String providerId, accountId, calendarId;

  /// Set on an occurrence of a series.
  final String? seriesId;

  /// The iCalendar UID and SEQUENCE, and the original start of an
  /// occurrence, on events of an iCloud or CalDAV calendar.
  final String? uid;
  final int sequence;
  final DateTime? recurrenceId;
  final String title;
  final DateTime startUtc, endUtc;

  /// A date-only event, placed on its calendar dates as UTC days.
  final bool allDay;
  final String? organizerEmail;

  /// True for the user's own events, plain or with attendees.
  final bool userIsOrganizer;

  /// True when the user is among the attendees of someone else's event;
  /// false on a calendar the user only sees, such as a shared one.
  final bool userIsInvited;

  /// The user's answer to an invitation they received.
  final Response? userResponse;

  /// False when the provider cannot send an answer to this invitation's
  /// organizer, so the user answers it in another app.
  final bool canRespond;

  /// True when the answer goes to the organizer as mail sent by Unitempo
  /// rather than through the provider.
  final bool answerByMail;

  /// True on the user's copy of an invitation the organizer cancelled; it
  /// stays until the user removes it.
  final bool cancelled;

  /// True on an invitation held in Unitempo, in no calendar until the user
  /// answers it.
  final bool pending;

  /// True on the user's meeting when some attendees' answers go by mail to
  /// the organizer's address and never reach the provider, so their status
  /// can stay unanswered here.
  final bool answersByMailMayBeMissing;
  final List<Attendee> attendees;
  final String? location, onlineMeetingUrl;

  /// The description as [readDescription] gives it.
  final String? notes;

  /// True when the description has formatting the [notes] lose, so an edit
  /// that changes them writes the words without it.
  final bool notesFormatted;

  bool get isInvitation => userIsInvited && !userIsOrganizer;
  bool get awaitingAnswer => isInvitation && userResponse == null;
  bool get isPlain => userIsOrganizer && attendees.isEmpty;
  Duration get duration => endUtc.difference(startUtc);

  CalendarEvent copyWith({
    String? title,
    DateTime? startUtc,
    DateTime? endUtc,
    Response? userResponse,
    List<Attendee>? attendees,
    String? location,
    String? onlineMeetingUrl,
  }) => CalendarEvent(
    providerId: providerId,
    accountId: accountId,
    calendarId: calendarId,
    seriesId: seriesId,
    uid: uid,
    sequence: sequence,
    recurrenceId: recurrenceId,
    title: title ?? this.title,
    startUtc: startUtc ?? this.startUtc,
    endUtc: endUtc ?? this.endUtc,
    allDay: allDay,
    organizerEmail: organizerEmail,
    userIsOrganizer: userIsOrganizer,
    userIsInvited: userIsInvited,
    userResponse: userResponse ?? this.userResponse,
    canRespond: canRespond,
    answerByMail: answerByMail,
    cancelled: cancelled,
    pending: pending,
    answersByMailMayBeMissing: answersByMailMayBeMissing,
    attendees: attendees ?? this.attendees,
    location: location ?? this.location,
    onlineMeetingUrl: onlineMeetingUrl ?? this.onlineMeetingUrl,
    notes: notes,
    notesFormatted: notesFormatted,
  );
}

bool _isMidnight(DateTime t) => t.hour == 0 && t.minute == 0 && t.second == 0;

void _checkTimes(DateTime startUtc, DateTime endUtc) {
  if (!startUtc.isUtc || !endUtc.isUtc) {
    throw ArgumentError('event times must be UTC');
  }
  if (endUtc.isBefore(startUtc)) {
    throw ArgumentError.value(endUtc, 'endUtc', 'is before the start');
  }
}

/// What the event editor sends: the event's content, the same for a new
/// event and for an edit.
final class EventContent {
  EventContent({
    required this.title,
    required this.startUtc,
    required this.endUtc,
    this.attendeeEmails = const [],
    this.location,
    this.onlineMeetingUrl,
    this.courtesyLine,
    this.notes,
  }) {
    _checkTimes(startUtc, endUtc);
  }

  final String title;
  final DateTime startUtc, endUtc;
  final List<String> attendeeEmails;
  final String? location, onlineMeetingUrl, courtesyLine, notes;

  /// The description to write: the courtesy line, the notes, then the
  /// meeting link unless the notes hold it or the service keeps it in its
  /// own field as [serviceLink]. The services have no field for a meeting
  /// link they did not create, so the link goes under the description.
  String? describe({String? serviceLink}) {
    final link = onlineMeetingUrl;
    final parts = [
      ?courtesyLine,
      ?notes,
      if (link != null && link != serviceLink && !(notes ?? '').contains(link))
        link,
    ];
    return parts.isEmpty ? null : parts.join('\n\n');
  }
}

/// The notes in a stored description and its meeting link: [link], the
/// one the service keeps in its own field, or else a link alone in the
/// last paragraph, where [EventContent.describe] puts it. A courtesy line
/// is not part of the notes.
({String? notes, String? link}) readDescription(String? text, {String? link}) {
  final paragraphs = [
    for (final paragraph in _paragraphs(text))
      if (!isCourtesyLine(paragraph)) paragraph,
  ];
  final last = paragraphs.lastOrNull;
  if (last != null && (last == link || (link == null && _isLink(last)))) {
    paragraphs.removeLast();
    link = last;
  }
  return (
    notes: paragraphs.isEmpty ? null : paragraphs.join('\n\n'),
    link: link,
  );
}

/// Whether [a] and [b] are the same paragraphs, whatever the blank lines
/// and line endings between them.
bool sameDescription(String? a, String? b) =>
    _paragraphs(a).join('\n\n') == _paragraphs(b).join('\n\n');

List<String> _paragraphs(String? text) => [
  for (final paragraph
      in (text ?? '').replaceAll('\r\n', '\n').split(_blankLine))
    if (paragraph.trim().isNotEmpty) paragraph.trim(),
];

bool _isLink(String text) => _link.hasMatch(text);

final _blankLine = RegExp(r'\n\s*\n');
final _link = RegExp(r'^https?://\S+$');
