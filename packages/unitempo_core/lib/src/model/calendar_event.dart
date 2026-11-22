// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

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
    required this.title,
    required this.startUtc,
    required this.endUtc,
    this.organizerEmail,
    required this.userIsOrganizer,
    this.userResponse,
    List<Attendee> attendees = const [],
    this.location,
    this.onlineMeetingUrl,
  }) : attendees = List.unmodifiable(attendees) {
    _checkTimes(startUtc, endUtc);
  }

  final String providerId, accountId, calendarId;

  /// Set on an occurrence of a series.
  final String? seriesId;
  final String title;
  final DateTime startUtc, endUtc;
  final String? organizerEmail;

  /// True for the user's own events, plain or with attendees.
  final bool userIsOrganizer;

  /// The user's answer to an invitation they received.
  final Response? userResponse;
  final List<Attendee> attendees;
  final String? location, onlineMeetingUrl;

  bool get isInvitation => !userIsOrganizer;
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
    title: title ?? this.title,
    startUtc: startUtc ?? this.startUtc,
    endUtc: endUtc ?? this.endUtc,
    organizerEmail: organizerEmail,
    userIsOrganizer: userIsOrganizer,
    userResponse: userResponse ?? this.userResponse,
    attendees: attendees ?? this.attendees,
    location: location ?? this.location,
    onlineMeetingUrl: onlineMeetingUrl ?? this.onlineMeetingUrl,
  );
}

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
    this.description,
  }) {
    _checkTimes(startUtc, endUtc);
  }

  final String title;
  final DateTime startUtc, endUtc;
  final List<String> attendeeEmails;
  final String? location, onlineMeetingUrl, description;
}
