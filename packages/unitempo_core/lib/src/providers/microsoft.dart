// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/oauth.dart';
import '../model/calendar.dart';
import '../model/calendar_color.dart';
import '../model/calendar_event.dart';
import '../model/calendar_provider.dart';
import '../model/series.dart';
import '../time/recurrence.dart';
import '../time/windows_zones.dart';
import '../time/zone.dart';
import 'html_text.dart';
import 'remembered.dart';

const _api = 'https://graph.microsoft.com/v1.0/me';

const _viewFields =
    'id,subject,start,end,isAllDay,isCancelled,isOrganizer,organizer,'
    'attendees,responseStatus,location,onlineMeeting,seriesMasterId,type';

/// Microsoft Graph for one signed-in account, work, school or personal.
/// Event ids carry their calendar, as `<calendar id, URI-encoded>/<event id>`.
class MicrosoftCalendarProvider
    implements CalendarProvider, FindsInvitations, EditsSeries {
  MicrosoftCalendarProvider({
    required this.accountId,
    required this.accessToken,
    http.Client? httpClient,
    Future<void> Function(Duration)? wait,
  }) : _http = httpClient ?? http.Client(),
       _wait = wait ?? Future<void>.delayed;

  static const scopes = [
    'https://graph.microsoft.com/Calendars.ReadWrite',
    'offline_access',
  ];

  static OAuthClient oauthClient({
    required String clientId,
    bool ios = false,
  }) => OAuthClient(
    authorizationEndpoint: Uri.parse(
      'https://login.microsoftonline.com/common/oauth2/v2.0/authorize',
    ),
    tokenEndpoint: Uri.parse(
      'https://login.microsoftonline.com/common/oauth2/v2.0/token',
    ),
    clientId: clientId,
    scopes: scopes,
    extraAuthorizationParameters: const {'prompt': 'select_account'},
    loopbackHost: 'localhost',
    redirectUri: ios ? Uri.parse('msauth.com.excelano.unitempo://auth') : null,
  );

  /// The account's email address.
  @override
  final String accountId;

  /// A valid access token, refreshed by the caller as needed.
  final Future<String> Function() accessToken;
  final http.Client _http;
  final Future<void> Function(Duration) _wait;

  /// Graph turns away an application with more than four requests in
  /// flight to one mailbox (MailboxConcurrency).
  final _gate = _Gate(4);

  /// The calendar list [listCalendars] read last, which [listEvents] reuses.
  late final _calendarList = Remembered(
    () => _pages(Uri.parse('$_api/calendars')),
  );

  /// The address of the account, as the owner of its default calendar.
  Future<String> accountAddress() async {
    final calendar = await _send('GET', Uri.parse('$_api/calendar'));
    return (calendar['owner']! as Map<String, Object?>)['address']! as String;
  }

  @override
  Future<List<Calendar>> listCalendars() async => [
    for (final c in await _calendarList(fresh: true))
      Calendar(
        id: c['id']! as String,
        accountId: accountId,
        name: c['name'] as String? ?? '',
        writable: c['canEdit'] == true,
        color: parseCalendarColor(c['hexColor'] as String?),
      ),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(
    DateTime fromUtc,
    DateTime toUtc,
  ) async {
    final calendars = await _calendarList();
    final perCalendar = await Future.wait([
      for (final c in calendars)
        _pages(
          _calendar(c['id']! as String, 'calendarView').replace(
            queryParameters: {
              'startDateTime': _rfc3339(fromUtc),
              'endDateTime': _rfc3339(toUtc),
              r'$select': _viewFields,
              r'$top': '500',
            },
          ),
        ).then(
          (items) => [
            for (final item in items)
              _event(c['id']! as String, item, writable: c['canEdit'] == true),
          ].where((e) => !e.cancelled || e.isInvitation).toList(),
        ),
    ]);
    return [for (final events in perCalendar) ...events];
  }

  /// Exchange keeps a cancelled invitation, marked cancelled, until the
  /// user removes it.
  @override
  Future<CalendarEvent?> findInvitation(
    String uid, {
    DateTime? occurrence,
  }) async {
    for (final c in await _pages(Uri.parse('$_api/calendars'))) {
      final calendarId = c['id']! as String;
      final writable = c['canEdit'] == true;
      final items = await _pages(
        _calendar(calendarId, 'events').replace(
          queryParameters: {
            r'$filter': "iCalUId eq '${uid.replaceAll("'", "''")}'",
            r'$select': _viewFields,
          },
        ),
      );
      for (final item in items) {
        if (occurrence == null) {
          return _event(calendarId, item, writable: writable);
        }
        final instances = await _pages(
          Uri.parse('${_eventUrl(item['id']! as String)}/instances').replace(
            queryParameters: {
              'startDateTime': _rfc3339(occurrence),
              'endDateTime': _rfc3339(
                occurrence.add(const Duration(minutes: 1)),
              ),
              r'$select': _viewFields,
            },
          ),
        );
        for (final instance in instances) {
          if (_instant(instance['start']! as Map<String, Object?>) ==
              occurrence) {
            return _event(calendarId, instance, writable: writable);
          }
        }
      }
    }
    return null;
  }

  @override
  Future<CalendarEvent> getEvent(String id) async {
    final (calendarId, eventId) = _split(id);
    final [calendar, item] = await Future.wait([
      _send(
        'GET',
        Uri.parse('$_api/calendars/${Uri.encodeComponent(calendarId)}'),
      ),
      _send('GET', _eventUrl(eventId)),
    ]);
    return _event(calendarId, item, writable: calendar['canEdit'] == true);
  }

  @override
  Future<CalendarEvent> createEvent(NewEvent event) async {
    final content = event.content;
    final item = await _send(
      'POST',
      _calendar(event.calendarId, 'events'),
      body: {
        ..._times(content),
        'attendees': [
          for (final email in content.attendeeEmails) _newAttendee(email),
        ],
        if (content.location case final location?)
          'location': {'displayName': location},
        if (content.describe() case final description?)
          'body': {'contentType': 'text', 'content': description},
        if (event.recurrence case final r?)
          'recurrence': _recurrence(r, content.startUtc),
      },
    );
    return _event(event.calendarId, item);
  }

  @override
  Future<CalendarEvent> updateEvent(String id, EventContent content) =>
      _patch(id, content, times: true);

  @override
  bool get keepsCancelledOnRetime => false;

  @override
  Future<SeriesRule> seriesRule(String seriesId, {DateTime? atUtc}) async {
    final (_, eventId) = _split(seriesId);
    final master = await _send('GET', _eventUrl(eventId));
    final startUtc = _instant(master['start']! as Map<String, Object?>);
    final recurrence = master['recurrence']! as Map<String, Object?>;
    final pattern = recurrence['pattern']! as Map<String, Object?>;
    final range = recurrence['range']! as Map<String, Object?>;
    final zoneName = range['recurrenceTimeZone'] as String? ?? 'UTC';
    final zone = zoneName == 'UTC' ? null : windowsZones[zoneName] ?? zoneName;
    final known = zone == null || windowsZones.containsKey(zoneName);
    final frequency = switch (pattern['type']) {
      'daily' => RecurrenceFrequency.daily,
      'weekly' => RecurrenceFrequency.weekly,
      _ => null,
    };
    final localWeekdays = {
      for (final d in (pattern['daysOfWeek'] as List? ?? const []))
        _weekdayNames.indexOf(d as String) + 1,
    };
    final count = range['type'] == 'numbered'
        ? range['numberOfOccurrences'] as int?
        : null;
    final until = range['type'] == 'endDate' && known
        ? endOfDay(DateTime.parse('${range['endDate']}T00:00:00Z'), zone)
        : null;
    final interval = pattern['interval'] as int? ?? 1;
    final rule = frequency == null || !known
        ? null
        : utcRule(
            frequency: frequency,
            interval: interval,
            weekdays: localWeekdays,
            count: count,
            untilUtc: until,
            firstStartUtc: startUtc,
            zone: zone,
            nextStartUtc: atUtc,
            weekStart: switch (pattern['firstDayOfWeek']) {
              final String d when _weekdayNames.contains(d) =>
                _weekdayNames.indexOf(d) + 1,
              _ => DateTime.monday,
            },
          );
    var cancelled = <DateTime>{};
    var changed = <DateTime>{};
    if (rule != null) {
      final horizon = (atUtc ?? DateTime.now().toUtc()).add(
        const Duration(days: 730),
      );
      final instances = await _pages(
        Uri.parse('${_eventUrl(eventId)}/instances').replace(
          queryParameters: {
            'startDateTime': _rfc3339(startUtc),
            'endDateTime': _rfc3339(horizon),
            r'$select': 'id,type,originalStart,start',
            r'$top': '500',
          },
        ),
      );
      final held = {
        for (final i in instances)
          DateTime.parse(i['originalStart']! as String).toUtc(),
      };
      changed = {
        for (final i in instances)
          if (i['type'] == 'exception')
            DateTime.parse(i['originalStart']! as String).toUtc(),
      };
      cancelled = {
        for (final s in _localSeries(
          frequency!,
          interval,
          localWeekdays,
          count,
          until,
          startUtc,
          zone,
        ).takeWhile((s) => s.isBefore(horizon)))
          if (!held.contains(s)) s,
      };
    }
    return SeriesRule(
      startUtc: startUtc,
      endUtc: _instant(master['end']! as Map<String, Object?>),
      recurrence: rule,
      zone: zone,
      cancelled: cancelled,
      changed: changed,
    );
  }

  @override
  Future<CalendarEvent> updateSeries(String seriesId, SeriesEdit edit) =>
      _patch(
        seriesId,
        edit.content,
        times: edit.retimed,
        recurrence: edit.recurrence,
      );

  Future<CalendarEvent> _patch(
    String id,
    EventContent content, {
    required bool times,
    UtcRecurrence? recurrence,
  }) async {
    final (calendarId, eventId) = _split(id);
    final url = _eventUrl(eventId);
    final current = await _send('GET', url);
    final description = content.describe(serviceLink: _joinUrl(current));
    final kept = {
      for (final a in _attendeesOf(current))
        _address(a).toLowerCase(): {
          'emailAddress': a['emailAddress'],
          'type': a['type'] ?? 'required',
        },
    };
    final item = await _send(
      'PATCH',
      url,
      body: {
        if (times) ..._times(content) else 'subject': content.title,
        if (recurrence != null)
          'recurrence': _recurrence(recurrence, content.startUtc),
        'location': {'displayName': content.location ?? ''},
        if (!sameDescription(description, _body(current)))
          'body': {'contentType': 'text', 'content': description ?? ''},
        'attendees': [
          for (final email in content.attendeeEmails)
            kept[email.toLowerCase()] ?? _newAttendee(email),
        ],
      },
    );
    return _event(calendarId, item);
  }

  @override
  Future<void> respond(String id, Response response) async {
    final (_, eventId) = _split(id);
    final action = switch (response) {
      Response.accepted => 'accept',
      Response.tentative => 'tentativelyAccept',
      Response.declined => 'decline',
    };
    await _send(
      'POST',
      Uri.parse('${_eventUrl(eventId)}/$action'),
      body: {'sendResponse': true},
    );
  }

  @override
  Future<void> cancelEvent(String id) async {
    final (_, eventId) = _split(id);
    await _send('DELETE', _eventUrl(eventId));
  }

  @override
  Future<void> cancelOccurrence(
    String seriesId,
    DateTime occurrenceStartUtc,
  ) async {
    final (_, masterId) = _split(seriesId);
    final instances = await _pages(
      Uri.parse('${_eventUrl(masterId)}/instances').replace(
        queryParameters: {
          'startDateTime': _rfc3339(occurrenceStartUtc),
          'endDateTime': _rfc3339(
            occurrenceStartUtc.add(const Duration(minutes: 1)),
          ),
        },
      ),
    );
    for (final item in instances) {
      if (_instant(item['start']! as Map<String, Object?>) ==
          occurrenceStartUtc) {
        await _send('DELETE', _eventUrl(item['id']! as String));
        return;
      }
    }
    throw ProviderException(
      404,
      'No occurrence at ${_rfc3339(occurrenceStartUtc)}',
    );
  }

  Uri _calendar(String calendarId, String path) =>
      Uri.parse('$_api/calendars/${Uri.encodeComponent(calendarId)}/$path');

  Uri _eventUrl(String eventId) =>
      Uri.parse('$_api/events/${Uri.encodeComponent(eventId)}');

  /// [writable] tells the user's own events and invitations from those on a
  /// calendar the user only reads, such as a subscribed feed.
  CalendarEvent _event(
    String calendarId,
    Map<String, Object?> item, {
    bool writable = true,
  }) {
    final organizer = item['organizer'] as Map<String, Object?>?;
    final organizerAddress = organizer == null
        ? null
        : _address(organizer).toLowerCase();

    // An invitation from outside Exchange lists its organizer as an attendee
    // with no response.
    final attendees = [
      for (final a in _attendeesOf(item))
        if (a['type'] != 'resource' &&
            _address(a).toLowerCase() != organizerAddress)
          a,
    ];
    final userIsOrganizer = writable && item['isOrganizer'] == true;
    final ownResponse =
        (item['responseStatus'] as Map<String, Object?>?)?['response'];
    final listed = attendees.any(
      (a) => _address(a).toLowerCase() == accountId.toLowerCase(),
    );
    final allDay = item['isAllDay'] == true;
    final eventId = item['id']! as String;
    final description = readDescription(_body(item), link: _joinUrl(item));
    return CalendarEvent(
      providerId: '${Uri.encodeComponent(calendarId)}/$eventId',
      accountId: accountId,
      calendarId: calendarId,
      seriesId: switch (item['seriesMasterId']) {
        final String masterId => '${Uri.encodeComponent(calendarId)}/$masterId',
        _ => null,
      },
      title: item['subject'] as String? ?? '',
      startUtc: _instant(item['start']! as Map<String, Object?>, allDay),
      endUtc: _instant(item['end']! as Map<String, Object?>, allDay),
      allDay: allDay,
      organizerEmail: organizer == null ? null : _address(organizer),
      userIsOrganizer: userIsOrganizer,
      userIsInvited:
          writable &&
          !userIsOrganizer &&
          (listed || (ownResponse != null && ownResponse != 'none')),
      userResponse: switch (ownResponse) {
        'accepted' => Response.accepted,
        'tentativelyAccepted' => Response.tentative,
        'declined' => Response.declined,
        _ => null,
      },
      canRespond: item['isCancelled'] != true,
      cancelled: item['isCancelled'] == true,
      attendees: [
        for (final a in attendees)
          Attendee(
            email: _address(a),
            name:
                (a['emailAddress']! as Map<String, Object?>)['name'] as String?,
            status: switch ((a['status']
                as Map<String, Object?>?)?['response']) {
              'accepted' => AttendeeStatus.accepted,
              'tentativelyAccepted' => AttendeeStatus.tentative,
              'declined' => AttendeeStatus.declined,
              _ => AttendeeStatus.needsAction,
            },
          ),
      ],
      location: switch ((item['location']
          as Map<String, Object?>?)?['displayName']) {
        final String name when name.isNotEmpty => name,
        _ => null,
      },
      onlineMeetingUrl: description.link,
      notes: description.notes,
      notesFormatted: _bodyFormatted(item),
    );
  }

  /// Every item across `@odata.nextLink` pages.
  Future<List<Map<String, Object?>>> _pages(Uri url) async {
    final items = <Map<String, Object?>>[];
    Uri? next = url;
    while (next != null) {
      final page = await _send('GET', next);
      items.addAll(
        (page['value'] as List? ?? const []).cast<Map<String, Object?>>(),
      );
      next = switch (page['@odata.nextLink']) {
        final String link => Uri.parse(link),
        _ => null,
      };
    }
    return items;
  }

  /// Sends a request with every time read back in UTC, once more after
  /// the wait Graph asks for when it turns the first away as too many.
  /// Graph notifies attendees of a change by itself.
  Future<Map<String, Object?>> _send(
    String method,
    Uri url, {
    Map<String, Object?>? body,
  }) async {
    var response = await _sendOnce(method, url, body);
    if (response.statusCode == 429) {
      final seconds = int.tryParse(response.headers['retry-after'] ?? '');
      await _wait(Duration(seconds: seconds ?? 1));
      response = await _sendOnce(method, url, body);
    }
    final decoded = response.body.isEmpty
        ? const <String, Object?>{}
        : jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, Object?>;
    if (response.statusCode >= 300) {
      final error = decoded['error'] as Map<String, Object?>?;
      throw ProviderException(
        response.statusCode,
        error?['message'] as String? ?? response.reasonPhrase ?? '',
      );
    }
    return decoded;
  }

  Future<http.Response> _sendOnce(
    String method,
    Uri url,
    Map<String, Object?>? body,
  ) => _gate.run(() async {
    final request = http.Request(method, url)
      ..headers['authorization'] = 'Bearer ${await accessToken()}'
      ..headers['prefer'] = 'outlook.timezone="UTC"';
    if (body != null) {
      request
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode(body);
    }
    return http.Response.fromStream(await _http.send(request));
  });
}

/// Runs at most [limit] tasks at once, the others waiting their turn in
/// the order they came.
class _Gate {
  _Gate(this.limit);

  final int limit;
  var _running = 0;
  final _waiting = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() task) async {
    if (_running < limit) {
      _running++;
    } else {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    try {
      return await task();
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeFirst().complete();
      } else {
        _running--;
      }
    }
  }
}

Map<String, Object?> _times(EventContent content) => {
  'subject': content.title,
  'start': {'dateTime': _graphTime(content.startUtc), 'timeZone': 'UTC'},
  'end': {'dateTime': _graphTime(content.endUtc), 'timeZone': 'UTC'},
};

/// The Teams link Graph keeps in its own field.
String? _joinUrl(Map<String, Object?> item) =>
    (item['onlineMeeting'] as Map<String, Object?>?)?['joinUrl'] as String?;

/// The body as text: Outlook writes HTML, and Unitempo text.
String? _body(Map<String, Object?> item) => switch (item['body']) {
  {'contentType': 'html', 'content': final String html} => htmlText(html),
  {'content': final String text} => text,
  _ => null,
};

/// Whether the body has formatting its text loses.
bool _bodyFormatted(Map<String, Object?> item) => switch (item['body']) {
  {'contentType': 'html', 'content': final String html} => isFormatted(html),
  _ => false,
};

Map<String, Object?> _newAttendee(String email) => {
  'emailAddress': {'address': email},
  'type': 'required',
};

const _weekdayNames = [
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
  'sunday',
];

Map<String, Object?> _recurrence(UtcRecurrence r, DateTime startUtc) {
  final weekly = r.frequency == RecurrenceFrequency.weekly;
  return {
    'pattern': {
      'type': weekly ? 'weekly' : 'daily',
      'interval': r.interval,
      if (weekly) ...{
        'daysOfWeek': [
          for (final d in r.weekdays.toList()..sort()) _weekdayNames[d - 1],
        ],
        'firstDayOfWeek': 'monday',
      },
    },
    'range': {
      'type': r.count != null
          ? 'numbered'
          : r.untilUtc != null
          ? 'endDate'
          : 'noEnd',
      'startDate': _date(startUtc),
      if (r.untilUtc != null) 'endDate': _date(r.occurrences(startUtc).last),
      'numberOfOccurrences': ?r.count,
      'recurrenceTimeZone': 'UTC',
    },
  };
}

/// `2026-03-13T15:00:00Z`
String _rfc3339(DateTime t) => '${_graphTime(t)}Z';

/// `2026-03-13T15:00:00`, the form Graph takes beside `timeZone: UTC`.
String _graphTime(DateTime t) =>
    t.toUtc().toIso8601String().split('.').first.replaceAll('Z', '');

String _date(DateTime t) => _graphTime(t).split('T').first;

/// A Graph start or end, read in UTC. An all-day event keeps its calendar
/// dates as UTC days.
DateTime _instant(Map<String, Object?> time, [bool allDay = false]) {
  if (time['timeZone'] != 'UTC') {
    throw ProviderException(0, 'Expected a UTC time, got ${time['timeZone']}');
  }
  final t = DateTime.parse('${time['dateTime']}Z');
  return allDay ? DateTime.utc(t.year, t.month, t.day) : t;
}

String _address(Map<String, Object?> person) =>
    (person['emailAddress']! as Map<String, Object?>)['address']! as String;

(String, String) _split(String id) {
  final slash = id.indexOf('/');
  return (Uri.decodeComponent(id.substring(0, slash)), id.substring(slash + 1));
}

List<Map<String, Object?>> _attendeesOf(Map<String, Object?> item) =>
    (item['attendees'] as List? ?? const []).cast<Map<String, Object?>>();

Iterable<DateTime> _localSeries(
  RecurrenceFrequency frequency,
  int interval,
  Set<int> localWeekdays,
  int? count,
  DateTime? untilUtc,
  DateTime startUtc,
  String? zone,
) {
  DateTime wall(DateTime utc) {
    if (zone == null) return utc;
    final l = localTime(utc, zone);
    return DateTime.utc(l.year, l.month, l.day, l.hour, l.minute);
  }

  final firstWall = wall(startUtc);
  final local = UtcRecurrence(
    frequency: frequency,
    interval: interval,
    weekdays: frequency == RecurrenceFrequency.weekly
        ? (localWeekdays.isEmpty ? {firstWall.weekday} : localWeekdays)
        : const {},
    count: count,
    untilUtc: untilUtc == null ? null : wall(untilUtc),
  );
  return local
      .occurrences(firstWall)
      .map((w) => zone == null ? w : utcFromWallClock(w, zone));
}
