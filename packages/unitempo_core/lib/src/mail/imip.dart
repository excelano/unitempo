// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import '../ical/ical.dart';
import '../model/calendar_event.dart';
import '../time/format.dart';
import '../time/time_locale.dart';
import 'mail.dart';

/// What answering an invitation by mail needs from it.
final class MailInvitation {
  MailInvitation({
    required this.uid,
    required this.sequence,
    required this.organizer,
    required this.title,
    required this.startUtc,
    this.recurrenceId,
    required this.invitedAddress,
  });

  final String uid;
  final int sequence;

  /// The organizer's address, where the answer goes.
  final String organizer;
  final String title;

  /// The start of the event, or of the one occurrence being answered.
  final DateTime startUtc;

  /// Set when one occurrence of a series is answered.
  final DateTime? recurrenceId;

  /// The address the invitation was sent to.
  final String invitedAddress;
}

/// The iTIP REPLY (RFC 6047) that answers [invitation] for its invited
/// address, sent from [from], with a line of text in [locale] for anyone
/// reading it as mail. Google matches the answer by the attendee it names;
/// Microsoft matches by the sender, and adds a sender it did not invite as
/// a new attendee.
MailMessage imipReply(
  MailInvitation invitation,
  Response response, {
  required String from,
  required DateTime now,
  TimeLocale locale = TimeLocale.en,
  String? messageId,
  String? inReplyTo,
  List<String> references = const [],
}) {
  final event = IcalComponent('VEVENT')
    ..set('UID', invitation.uid)
    ..set('DTSTAMP', icalUtc(now))
    ..set('SEQUENCE', '${invitation.sequence}');
  if (invitation.recurrenceId case final rid?) {
    event.set('RECURRENCE-ID', icalUtc(rid));
  }
  event
    ..set('DTSTART', icalUtc(invitation.startUtc))
    ..setText('SUMMARY', invitation.title)
    ..set('ORGANIZER', 'mailto:${invitation.organizer}')
    ..set(
      'ATTENDEE',
      'mailto:${invitation.invitedAddress}',
      params: {'PARTSTAT': _partstat(response)},
    );
  final calendar = IcalComponent('VCALENDAR')
    ..set('VERSION', '2.0')
    ..set('PRODID', '-//Excelano//Unitempo//EN')
    ..set('METHOD', 'REPLY');
  calendar.components.add(event);
  final (subject, verb) = _words(response, locale);
  return MailMessage(
    from: from,
    to: invitation.organizer,
    subject: '$subject: ${invitation.title}',
    text:
        '${invitation.invitedAddress} $verb: ${invitation.title}\n'
        '${formatLong(invitation.startUtc, locale: locale)}',
    calendar: calendar.encode(),
    calendarMethod: 'REPLY',
    date: now,
    messageId: messageId ?? newMessageId(from),
    inReplyTo: inReplyTo,
    references: references,
  );
}

/// The iTIP CANCEL (RFC 6047) of [vevent], from its organizer [from] to
/// the attendee [to], for a server that sends invitations but not their
/// cancellation. The event keeps its own start, zone and series rule, with
/// the zones [calendar] defines, and its SEQUENCE is raised by one.
MailMessage imipCancel(
  IcalComponent vevent,
  IcalComponent calendar, {
  required String from,
  required String to,
  required DateTime now,
  TimeLocale locale = TimeLocale.en,
  String? messageId,
  String? inReplyTo,
  List<String> references = const [],
}) {
  final sequence = int.tryParse(vevent.text('SEQUENCE') ?? '') ?? 0;
  final event = IcalComponent('VEVENT')
    ..set('UID', vevent.text('UID') ?? '')
    ..set('DTSTAMP', icalUtc(now))
    ..set('SEQUENCE', '${sequence + 1}');
  for (final name in const [
    'RECURRENCE-ID',
    'DTSTART',
    'DTEND',
    'DURATION',
    'RRULE',
    'RDATE',
    'EXDATE',
    'SUMMARY',
    'ORGANIZER',
  ]) {
    event.properties.addAll(vevent.all(name));
  }
  event
    ..set('ATTENDEE', 'mailto:$to')
    ..set('STATUS', 'CANCELLED');
  final cancel = IcalComponent('VCALENDAR')
    ..set('VERSION', '2.0')
    ..set('PRODID', '-//Excelano//Unitempo//EN')
    ..set('METHOD', 'CANCEL');
  cancel.components
    ..addAll(calendar.components.where((c) => c.name == 'VTIMEZONE'))
    ..add(event);
  final title = vevent.text('SUMMARY') ?? '';
  final start = icalInstant(vevent.property('DTSTART')!, calendar);
  final word = switch (locale) {
    TimeLocale.en => 'Cancelled',
    TimeLocale.de => 'Abgesagt',
  };
  return MailMessage(
    from: from,
    to: to,
    subject: '$word: $title',
    text: '$word: $title\n${formatLong(start, locale: locale)}',
    calendar: cancel.encode(),
    calendarMethod: 'CANCEL',
    date: now,
    messageId: messageId ?? newMessageId(from),
    inReplyTo: inReplyTo,
    references: references,
  );
}

String _partstat(Response response) => switch (response) {
  Response.accepted => 'ACCEPTED',
  Response.tentative => 'TENTATIVE',
  Response.declined => 'DECLINED',
};

(String, String) _words(Response response, TimeLocale locale) =>
    switch ((locale, response)) {
      (TimeLocale.en, Response.accepted) => ('Accepted', 'has accepted'),
      (TimeLocale.en, Response.tentative) => (
        'Tentative',
        'has tentatively accepted',
      ),
      (TimeLocale.en, Response.declined) => ('Declined', 'has declined'),
      (TimeLocale.de, Response.accepted) => ('Zugesagt', 'hat zugesagt'),
      (TimeLocale.de, Response.tentative) => (
        'Mit Vorbehalt',
        'hat mit Vorbehalt zugesagt',
      ),
      (TimeLocale.de, Response.declined) => ('Abgelehnt', 'hat abgelehnt'),
    };
