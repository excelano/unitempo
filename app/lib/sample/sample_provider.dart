// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/widgets.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../l10n/app_localizations.dart';

const sampleUserEmail = 'you@example.com';

/// An in-memory account standing in for a provider: it keeps series as
/// rules and expands them on reading, as a provider does. Its calendars and
/// meetings are named in the language of [strings], English by default.
class SampleProvider implements CalendarProvider, EditsSeries {
  SampleProvider({
    required DateTime now,
    AppLocalizations? strings,
    int firstWeekday = DateTime.monday,
  }) : _strings = strings ?? lookupAppLocalizations(const Locale('en')) {
    _seed(DateTime.utc(now.year, now.month, now.day), firstWeekday);
  }

  final AppLocalizations _strings;

  @override
  final String accountId = 'sample';

  late final _calendars = [
    Calendar(
      id: 'work',
      accountId: accountId,
      name: _strings.sampleWork,
      writable: true,
    ),
    Calendar(
      id: 'personal',
      accountId: accountId,
      name: _strings.samplePersonal,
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
      notes: event.content.notes,
    );
    if (event.recurrence case final recurrence?) {
      _series[id] = _Series(template, recurrence);
    } else {
      _singles[id] = template;
    }
    return template;
  }

  @override
  bool get keepsCancelledOnRetime => false;

  @override
  Future<SeriesRule> seriesRule(String seriesId, {DateTime? atUtc}) async {
    final s = _series[seriesId]!;
    return SeriesRule(
      startUtc: s.template.startUtc,
      endUtc: s.template.endUtc,
      recurrence: s.recurrence,
      cancelled: {...s.cancelled},
      changed: {...s.changed.keys},
    );
  }

  @override
  Future<CalendarEvent> updateSeries(String seriesId, SeriesEdit edit) async {
    final s = _series[seriesId]!;
    final content = edit.content;
    final template = _edited(
      s.template,
      edit.retimed
          ? content
          : EventContent(
              title: content.title,
              startUtc: s.template.startUtc,
              endUtc: s.template.endUtc,
              attendeeEmails: content.attendeeEmails,
              location: content.location,
              onlineMeetingUrl: content.onlineMeetingUrl,
              notes: content.notes,
            ),
    );
    final next = _Series(template, edit.recurrence ?? s.recurrence);
    if (!edit.retimed) {
      next.cancelled.addAll(s.cancelled);
      next.changed.addAll(s.changed);
    }
    _series[seriesId] = next;
    return template;
  }

  @override
  Future<CalendarEvent> updateEvent(String id, EventContent content) async {
    if (_series.values.expand((s) => s.occurrenceById(id)).firstOrNull
        case final occurrence?) {
      final s = _series[occurrence.seriesId]!;
      return s.changed[occurrence.startUtc] = _edited(occurrence, content);
    }
    return _singles[id] = _edited(_singles[id]!, content);
  }

  CalendarEvent _edited(CalendarEvent event, EventContent content) {
    final statuses = {for (final a in event.attendees) a.email: a};
    return CalendarEvent(
      providerId: event.providerId,
      accountId: accountId,
      calendarId: event.calendarId,
      seriesId: event.seriesId,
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
      notes: content.notes,
    );
  }

  @override
  Future<void> respond(String id, Response response) async {
    _singles[id] = _singles[id]!.copyWith(userResponse: response);
  }

  @override
  Future<CalendarEvent> getEvent(String id) async =>
      _singles[id] ??
      _series[id]?.template ??
      _series.values.expand((s) => s.occurrenceById(id)).first;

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

  /// Seeds the week of [today], the week starting on [firstWeekday], from
  /// its Monday, so the week looks the same whichever day the app opens on.
  /// Most meetings fall in the hours the Americas and Europe share, 13:00 to
  /// 21:00 UTC.
  void _seed(DateTime today, int firstWeekday) {
    final start = today.subtract(
      Duration(days: (today.weekday - firstWeekday) % 7),
    );
    final monday = start.add(
      Duration(days: (DateTime.monday - start.weekday) % 7),
    );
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
      String? notes,
      bool notesFormatted = false,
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
        notes: notes,
        notesFormatted: notesFormatted,
      );
    }

    const minutes = Duration(minutes: 1);
    final weekly = event(
      _strings.sampleWeeklySync,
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
        _strings.sampleCallWithCarlos,
        at(3, 1),
        minutes * 30,
        attendees: {'carlos@example.com': AttendeeStatus.needsAction},
      ),
      event(
        _strings.sampleRoadmapReview,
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
        _strings.sampleDesignCritique,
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
      event(
        _strings.sampleFocusBlock,
        at(1, 16),
        minutes * 120,
        calendarId: 'personal',
        notes: _strings.sampleFocusNotes,
        notesFormatted: true,
      ),
      event(
        _strings.sampleVendorDemo,
        at(2, 14),
        minutes * 60,
        organizer: 'sales@example.net',
        response: Response.tentative,
        attendees: {
          'sales@example.net': AttendeeStatus.accepted,
          sampleUserEmail: AttendeeStatus.tentative,
        },
        location: _strings.sampleRoom,
      ),
      event(
        _strings.sampleReleaseWindow,
        at(2, 18),
        minutes * 120,
        attendees: {'ops@example.com': AttendeeStatus.accepted},
        notes: _strings.sampleReleaseNotes,
      ),
      event(
        _strings.sampleOffsitePlanning,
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
        _strings.sampleQuarterlyReview,
        at(11, 16),
        minutes * 60,
        organizer: 'maria@example.com',
        attendees: {
          'maria@example.com': AttendeeStatus.accepted,
          sampleUserEmail: AttendeeStatus.needsAction,
        },
      ),
      event(
        _strings.sampleDentist,
        at(13, 14),
        minutes * 60,
        calendarId: 'personal',
      ),
      event(
        _strings.sampleLunchWithLena,
        at(0, 11),
        minutes * 60,
        calendarId: 'personal',
      ),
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
  final changed = <DateTime, CalendarEvent>{};

  Iterable<CalendarEvent> occurrencesIn(
    DateTime fromUtc,
    DateTime toUtc,
  ) sync* {
    for (final start in recurrence.occurrences(template.startUtc)) {
      if (!start.isBefore(toUtc)) return;
      if (cancelled.contains(start)) continue;
      final occurrence = changed[start] ?? _occurrence(start);
      if (occurrence.startUtc.isBefore(toUtc) &&
          occurrence.endUtc.isAfter(fromUtc)) {
        yield occurrence;
      }
    }
  }

  Iterable<CalendarEvent> occurrenceById(String id) sync* {
    final prefix = '${template.providerId}@';
    if (!id.startsWith(prefix)) return;
    final start = DateTime.parse(id.substring(prefix.length));
    yield changed[start] ?? _occurrence(start);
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
