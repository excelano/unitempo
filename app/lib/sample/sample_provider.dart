// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:unitempo_core/unitempo_core.dart';

const sampleUserEmail = 'you@example.com';

/// An in-memory account standing in for a provider: it keeps series as
/// rules and expands them on reading, as a provider does.
class SampleProvider implements CalendarProvider {
  SampleProvider({required DateTime now}) {
    _seed(DateTime.utc(now.year, now.month, now.day));
  }

  @override
  final String accountId = 'sample';

  final _calendars = const [
    Calendar(id: 'work', accountId: 'sample', name: 'Work', writable: true),
    Calendar(
      id: 'personal',
      accountId: 'sample',
      name: 'Personal',
      writable: true,
    ),
  ];
  final _singles = <String, CalendarEvent>{};
  final _series = <String, _Series>{};
  var _nextId = 0;

  @override
  Future<List<Calendar>> listCalendars() async => _calendars;

  @override
  Future<List<CalendarEvent>> listEvents(
    DateTime fromUtc,
    DateTime toUtc,
  ) async {
    bool overlaps(CalendarEvent e) =>
        e.startUtc.isBefore(toUtc) && e.endUtc.isAfter(fromUtc);
    return [
      ..._singles.values.where(overlaps),
      for (final s in _series.values) ...s.occurrencesIn(fromUtc, toUtc),
    ];
  }

  @override
  Future<CalendarEvent> createEvent(NewEvent event) async {
    final id = 'event-${_nextId++}';
    final template = CalendarEvent(
      providerId: id,
      accountId: accountId,
      calendarId: event.calendarId,
      title: event.content.title,
      startUtc: event.content.startUtc,
      endUtc: event.content.endUtc,
      organizerEmail: sampleUserEmail,
      userIsOrganizer: true,
      attendees: [
        for (final email in event.content.attendeeEmails)
          Attendee(email: email, status: AttendeeStatus.needsAction),
      ],
      location: event.content.location,
      onlineMeetingUrl: event.content.onlineMeetingUrl,
    );
    if (event.recurrence case final recurrence?) {
      _series[id] = _Series(template, recurrence);
    } else {
      _singles[id] = template;
    }
    return template;
  }

  @override
  Future<CalendarEvent> updateEvent(String id, EventContent content) async {
    final event = _singles[id]!;
    final statuses = {for (final a in event.attendees) a.email: a};
    return _singles[id] = CalendarEvent(
      providerId: id,
      accountId: accountId,
      calendarId: event.calendarId,
      title: content.title,
      startUtc: content.startUtc,
      endUtc: content.endUtc,
      organizerEmail: event.organizerEmail,
      userIsOrganizer: true,
      attendees: [
        for (final email in content.attendeeEmails)
          statuses[email] ??
              Attendee(email: email, status: AttendeeStatus.needsAction),
      ],
      location: content.location,
      onlineMeetingUrl: content.onlineMeetingUrl,
    );
  }

  @override
  Future<void> respond(String id, Response response) async {
    _singles[id] = _singles[id]!.copyWith(userResponse: response);
  }

  @override
  Future<CalendarEvent> getEvent(String id) async =>
      _singles[id] ?? _series.values.expand((s) => s.occurrenceById(id)).first;

  @override
  Future<void> cancelEvent(String id) async {
    _singles.remove(id);
    _series.remove(id);
  }

  @override
  Future<void> cancelOccurrence(
    String seriesId,
    DateTime occurrenceStartUtc,
  ) async {
    _series[seriesId]!.cancelled.add(occurrenceStartUtc);
  }

  /// Seeds the week of [today], from its Monday, so the week looks the
  /// same whichever day the app opens on. Most meetings fall in the hours
  /// the Americas and Europe share, 13:00 to 21:00 UTC.
  void _seed(DateTime today) {
    final monday = today.subtract(Duration(days: today.weekday - 1));
    DateTime at(int days, int hour, [int minute = 0]) =>
        monday.add(Duration(days: days, hours: hour, minutes: minute));
    CalendarEvent event(
      String title,
      DateTime start,
      Duration length, {
      String calendarId = 'work',
      String organizer = sampleUserEmail,
      Response? response,
      Map<String, AttendeeStatus> attendees = const {},
      String? location,
      String? link,
    }) {
      final id = 'sample-${_nextId++}';
      return CalendarEvent(
        providerId: id,
        accountId: accountId,
        calendarId: calendarId,
        title: title,
        startUtc: start,
        endUtc: start.add(length),
        organizerEmail: organizer,
        userIsOrganizer: organizer == sampleUserEmail,
        userIsInvited:
            organizer != sampleUserEmail &&
            attendees.containsKey(sampleUserEmail),
        userResponse: response,
        attendees: [
          for (final MapEntry(key: email, value: status) in attendees.entries)
            Attendee(email: email, status: status),
        ],
        location: location,
        onlineMeetingUrl: link,
      );
    }

    const minutes = Duration(minutes: 1);
    final weekly = event(
      'Weekly sync with Houston',
      monday.subtract(const Duration(days: 7)).add(const Duration(hours: 15)),
      minutes * 45,
      attendees: {
        'maria@example.com': AttendeeStatus.accepted,
        'jon@example.org': AttendeeStatus.tentative,
      },
      link: 'https://meet.example.com/weekly-sync',
    );
    _series[weekly.providerId] = _Series(
      weekly,
      UtcRecurrence(
        frequency: RecurrenceFrequency.weekly,
        weekdays: {DateTime.monday},
      ),
    );

    for (final e in [
      event(
        'Call with Carlos',
        at(3, 1),
        minutes * 30,
        attendees: {'carlos@example.com': AttendeeStatus.needsAction},
      ),
      event(
        'Roadmap review',
        at(4, 20),
        minutes * 60,
        organizer: 'aroha@example.co.nz',
        attendees: {
          'aroha@example.co.nz': AttendeeStatus.accepted,
          sampleUserEmail: AttendeeStatus.needsAction,
        },
        link: 'https://meet.example.com/roadmap',
      ),
      event(
        'Design critique',
        at(1, 13, 30),
        minutes * 60,
        organizer: 'priya@example.in',
        response: Response.accepted,
        attendees: {
          'priya@example.in': AttendeeStatus.accepted,
          sampleUserEmail: AttendeeStatus.accepted,
          'lena@example.de': AttendeeStatus.declined,
        },
      ),
      event('Focus block', at(1, 16), minutes * 120, calendarId: 'personal'),
      event(
        'Vendor demo',
        at(2, 14),
        minutes * 60,
        organizer: 'sales@example.net',
        response: Response.tentative,
        attendees: {
          'sales@example.net': AttendeeStatus.accepted,
          sampleUserEmail: AttendeeStatus.tentative,
        },
        location: 'Room 4',
      ),
      event(
        'Release window',
        at(2, 18),
        minutes * 120,
        attendees: {'ops@example.com': AttendeeStatus.accepted},
      ),
      event(
        'Offsite planning',
        at(3, 16, 30),
        minutes * 90,
        organizer: 'lena@example.de',
        response: Response.declined,
        attendees: {
          'lena@example.de': AttendeeStatus.accepted,
          sampleUserEmail: AttendeeStatus.declined,
        },
      ),
      event(
        'Quarterly review',
        at(11, 16),
        minutes * 60,
        organizer: 'maria@example.com',
        attendees: {
          'maria@example.com': AttendeeStatus.accepted,
          sampleUserEmail: AttendeeStatus.needsAction,
        },
      ),
      event('Dentist', at(13, 14), minutes * 60, calendarId: 'personal'),
      event('Lunch with Lena', at(0, 11), minutes * 60, calendarId: 'personal'),
    ]) {
      _singles[e.providerId] = e;
    }
  }
}

class _Series {
  _Series(this.template, this.recurrence);

  final CalendarEvent template;
  final UtcRecurrence recurrence;
  final cancelled = <DateTime>{};

  Iterable<CalendarEvent> occurrencesIn(
    DateTime fromUtc,
    DateTime toUtc,
  ) sync* {
    final length = template.duration;
    for (final start in recurrence.occurrences(template.startUtc)) {
      if (!start.isBefore(toUtc)) return;
      if (start.add(length).isAfter(fromUtc) && !cancelled.contains(start)) {
        yield _occurrence(start);
      }
    }
  }

  Iterable<CalendarEvent> occurrenceById(String id) sync* {
    final prefix = '${template.providerId}@';
    if (!id.startsWith(prefix)) return;
    yield _occurrence(DateTime.parse(id.substring(prefix.length)));
  }

  CalendarEvent _occurrence(DateTime start) => CalendarEvent(
    providerId: '${template.providerId}@${start.toIso8601String()}',
    accountId: template.accountId,
    calendarId: template.calendarId,
    seriesId: template.providerId,
    title: template.title,
    startUtc: start,
    endUtc: start.add(template.duration),
    organizerEmail: template.organizerEmail,
    userIsOrganizer: template.userIsOrganizer,
    userIsInvited: template.userIsInvited,
    userResponse: template.userResponse,
    attendees: template.attendees,
    location: template.location,
    onlineMeetingUrl: template.onlineMeetingUrl,
  );
}
