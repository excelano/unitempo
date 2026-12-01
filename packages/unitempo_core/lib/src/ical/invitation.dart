// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import '../mail/imip.dart';
import '../model/calendar_event.dart';
import 'ical.dart';

enum InvitationMethod { request, cancel, publish }

/// An invitation, update or cancellation as a mail client hands it over:
/// an iCalendar file with METHOD REQUEST or CANCEL (RFC 5546); or an event
/// file, with METHOD PUBLISH or none, which schedules no one.
final class ReceivedInvitation {
  ReceivedInvitation._(this.method, this.calendar, this.event);

  /// Throws a [FormatException] for anything but an invitation, update,
  /// cancellation or published event.
  factory ReceivedInvitation.parse(String source) {
    final calendar = IcalComponent.parse(source);
    final events = calendar.components.where((c) => c.name == 'VEVENT');
    if (events.isEmpty || events.any((e) => e.text('UID') == null)) {
      throw const FormatException('no event in the invitation');
    }
    return _read(
      _methodOf(calendar),
      calendar,
      events.where((e) => e.property('RECURRENCE-ID') == null).firstOrNull ??
          events.first,
    );
  }

  /// The events of a PUBLISH file or one without METHOD, one for each UID
  /// with its overrides; an event with no UID is given one made from its
  /// content, and one that cannot be read is left out. Throws a
  /// [FormatException] for any other file, or one with no readable event.
  static List<ReceivedInvitation> eventsOf(String source) {
    final calendar = IcalComponent.parse(source);
    if (_methodOf(calendar) != InvitationMethod.publish) {
      throw const FormatException('not an event file');
    }
    final groups = <String, List<IcalComponent>>{};
    for (final vevent in calendar.components.where((c) => c.name == 'VEVENT')) {
      if (!_readable(vevent, calendar)) continue;
      final copy = IcalComponent.parse(vevent.encode());
      if (copy.text('UID') == null) copy.set('UID', _contentUid(copy));
      (groups[copy.text('UID')!] ??= []).add(copy);
    }
    if (groups.isEmpty) throw const FormatException('no event in the file');
    final skeleton = IcalComponent(calendar.name)
      ..properties.addAll(calendar.properties)
      ..components.addAll(
        calendar.components.where((c) => c.name == 'VTIMEZONE'),
      );
    final skeletonText = skeleton.encode();
    final events = <ReceivedInvitation>[];
    for (final group in groups.values) {
      final own = IcalComponent.parse(skeletonText)..components.addAll(group);
      events.add(
        _read(
          InvitationMethod.publish,
          own,
          group.where((e) => e.property('RECURRENCE-ID') == null).firstOrNull ??
              group.first,
        ),
      );
    }
    return events;
  }

  static final _duration = RegExp(
    r'^[+-]?P(?=\d|T\d)(?:\d+W)?(?:\d+D)?(?:T(?=\d)(?:\d+H)?(?:\d+M)?(?:\d+S)?)?$',
  );

  static bool _readable(IcalComponent vevent, IcalComponent calendar) {
    final start = vevent.property('DTSTART');
    if (start == null) return false;
    try {
      for (final p in [
        start,
        ?vevent.property('DTEND'),
        ?vevent.property('RECURRENCE-ID'),
      ]) {
        icalInstant(p, calendar);
      }
      if (vevent.text('DURATION') case final duration?
          when !_duration.hasMatch(duration)) {
        return false;
      }
      return true;
    } on FormatException {
      return false;
    }
  }

  static InvitationMethod _methodOf(IcalComponent calendar) =>
      switch (calendar.text('METHOD')?.toUpperCase()) {
        'REQUEST' => InvitationMethod.request,
        'CANCEL' => InvitationMethod.cancel,
        'PUBLISH' || null => InvitationMethod.publish,
        _ => throw const FormatException('not an invitation or cancellation'),
      };

  static String _contentUid(IcalComponent vevent) {
    var hash = 0x811c9dc5;
    for (final unit in vevent.encode().codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return 'unitempo-${hash.toRadixString(16)}@unitempo';
  }

  static ReceivedInvitation _read(
    InvitationMethod method,
    IcalComponent calendar,
    IcalComponent event,
  ) {
    if (event.property('DTSTART') == null) {
      throw const FormatException('the event has no start');
    }
    final invitation = ReceivedInvitation._(method, calendar, event);
    // Reading the times throws a FormatException for one that is malformed.
    invitation
      ..startUtc
      ..endUtc
      ..recurrenceId;
    return invitation;
  }

  final InvitationMethod method;

  /// The whole file, time zones included.
  final IcalComponent calendar;

  /// The series, or the one event or occurrence the file is about.
  final IcalComponent event;

  String get uid => event.text('UID')!;
  int get sequence => int.tryParse(event.text('SEQUENCE') ?? '') ?? 0;
  String get title => event.text('SUMMARY') ?? '';
  String? get location => event.text('LOCATION');
  String? get description => event.text('DESCRIPTION');
  bool get repeats => event.property('RRULE') != null;
  bool get allDay => isIcalDate(event.property('DTSTART')!);

  DateTime get startUtc => icalInstant(event.property('DTSTART')!, calendar);

  DateTime get endUtc {
    if (event.property('DTEND') case final end?) {
      return icalInstant(end, calendar);
    }
    if (event.text('DURATION') case final duration?) {
      return startUtc.add(icalDuration(duration));
    }
    return startUtc.add(
      allDay ? const Duration(days: 1) : const Duration(hours: 1),
    );
  }

  /// Set when the file is about one occurrence of a series.
  DateTime? get recurrenceId => switch (event.property('RECURRENCE-ID')) {
    final rid? => icalInstant(rid, calendar),
    null => null,
  };

  String? get organizer => switch (event.property('ORGANIZER')) {
    final o? => icalAddress(o),
    null => null,
  };

  List<Attendee> get attendees => [
    for (final a in event.all('ATTENDEE'))
      if (icalAddress(a) != organizer)
        Attendee(
          email: icalAddress(a),
          name: switch (a.params['CN']) {
            final String cn when cn.toLowerCase() != icalAddress(a) => cn,
            _ => null,
          },
          status: switch (a.params['PARTSTAT']?.toUpperCase()) {
            'ACCEPTED' => AttendeeStatus.accepted,
            'TENTATIVE' => AttendeeStatus.tentative,
            'DECLINED' => AttendeeStatus.declined,
            _ => AttendeeStatus.needsAction,
          },
        ),
  ];

  /// The first attendee address that is one of [addresses], lower case.
  String? invitedAddress(Iterable<String> addresses) {
    final mine = {for (final a in addresses) a.toLowerCase()};
    return attendees.map((a) => a.email).where(mine.contains).firstOrNull;
  }

  /// What answering it by mail needs, for [invitedAddress].
  MailInvitation mailInvitation(String invitedAddress) => MailInvitation(
    uid: uid,
    sequence: sequence,
    organizer: organizer ?? '',
    title: title,
    startUtc: startUtc,
    recurrenceId: recurrenceId,
    invitedAddress: invitedAddress,
  );

  /// This series with [occurrence], a later update or cancellation of one
  /// of its occurrences, in place of anything earlier for that occurrence;
  /// a cancelled occurrence stays, marked cancelled.
  ReceivedInvitation withOccurrence(ReceivedInvitation occurrence) {
    final rid = occurrence.recurrenceId!;
    final merged = IcalComponent.parse(calendar.encode());
    merged.components.removeWhere((c) {
      final r = c.property('RECURRENCE-ID');
      return c.name == 'VEVENT' && r != null && icalInstant(r, merged) == rid;
    });
    final added = IcalComponent.parse(occurrence.event.encode());
    if (occurrence.method == InvitationMethod.cancel) {
      added.set('STATUS', 'CANCELLED');
    }
    merged.components.add(added);
    for (final zone in occurrence.calendar.components.where(
      (c) => c.name == 'VTIMEZONE',
    )) {
      final tzid = zone.text('TZID');
      if (!merged.components.any(
        (c) => c.name == 'VTIMEZONE' && c.text('TZID') == tzid,
      )) {
        merged.components.insert(0, IcalComponent.parse(zone.encode()));
      }
    }
    return ReceivedInvitation.parse(merged.encode());
  }

  String encode() => calendar.encode();
}
