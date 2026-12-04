// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import '../ical/invitation.dart';
import '../mail/imip.dart';
import '../time/recurrence.dart';
import 'calendar.dart';
import 'calendar_event.dart';
import 'series.dart';

final class NewEvent {
  const NewEvent({
    required this.calendarId,
    required this.content,
    this.recurrence,
  });

  final String calendarId;
  final EventContent content;
  final UtcRecurrence? recurrence;
}

/// One connected account. The provider sends every invitation, update,
/// cancellation and reply as a side effect of the change.
abstract interface class CalendarProvider {
  String get accountId;

  Future<List<Calendar>> listCalendars();

  /// Every calendar's events in [fromUtc, toUtc), series expanded.
  Future<List<CalendarEvent>> listEvents(DateTime fromUtc, DateTime toUtc);

  Future<CalendarEvent> createEvent(NewEvent event);

  /// For an event the user organizes.
  Future<CalendarEvent> updateEvent(String id, EventContent content);

  /// For an invitation the user received.
  Future<void> respond(String id, Response response);

  Future<CalendarEvent> getEvent(String id);

  /// One event, or a whole series by its series id.
  Future<void> cancelEvent(String id);

  Future<void> cancelOccurrence(String seriesId, DateTime occurrenceStartUtc);
}

/// A provider that moves an event between its own calendars as the same
/// event. Its attendees get an update, since the service names the new
/// calendar as the organizer.
abstract interface class MovesEvents {
  /// Moves the event, or the whole series by its series id, to
  /// [toCalendarId] in the same account.
  Future<void> moveEvent(String id, String toCalendarId);
}

/// A provider whose invitations from outside organizers are answered by
/// mail ([CalendarEvent.answerByMail]): Unitempo sends the answer and the
/// provider keeps it on the event.
abstract interface class AnswersByMail {
  Future<MailInvitation> mailInvitation(String id);

  /// Records [response] on the user's copy without telling anyone.
  Future<void> saveAnswer(String id, Response response);
}

/// A provider that receives invitations sent to its own account and
/// applies their updates and cancellations itself, so an invitation file
/// sent there is found rather than held (SPEC §7.5).
abstract interface class FindsInvitations {
  /// The event with [uid], or its [occurrence] when one is named; null when
  /// the account holds none.
  Future<CalendarEvent?> findInvitation(String uid, {DateTime? occurrence});
}

/// The user's copy of an invitation received by mail.
typedef CopyRef = ({String id, int sequence});

/// A provider that keeps the user's copies of invitations received by
/// mail, as the organizer's event with the user's answer on it. Nothing it
/// does sends anything to anyone.
abstract interface class KeepsInvitationCopies {
  /// The copy of [invitation]'s event in any of the user's calendars: an
  /// event with its UID that carries an organizer.
  Future<CopyRef?> findCopy(ReceivedInvitation invitation);

  /// Writes [invitation] to [calendarId] with [response] on [attendee].
  Future<void> saveCopy(
    String calendarId,
    ReceivedInvitation invitation,
    Response response,
    String attendee,
  );

  /// Applies the organizer's [update], keeping the user's answer unless the
  /// time changed.
  Future<void> updateCopy(String id, ReceivedInvitation update);

  /// Marks the copy, or the occurrence [cancellation] names, as cancelled.
  Future<void> cancelCopy(String id, ReceivedInvitation cancellation);

  /// The copy as an event, or its [occurrence] when one is named.
  Future<CalendarEvent> copyEvent(String id, {DateTime? occurrence});

  /// Adds [event], from an event file, to [calendarId] as received, with no
  /// one scheduled. Throws a [ProviderException] with status 412 when the
  /// calendar already holds an event with its UID.
  Future<void> addEvent(String calendarId, ReceivedInvitation event);
}

/// A provider refused or failed a request.
final class ProviderException implements Exception {
  const ProviderException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'ProviderException $statusCode: $message';
}

abstract interface class EditsSeries {
  Future<SeriesRule> seriesRule(String seriesId, {DateTime? atUtc});
  Future<CalendarEvent> updateSeries(String seriesId, SeriesEdit edit);
  bool get keepsCancelledOnRetime;
}
