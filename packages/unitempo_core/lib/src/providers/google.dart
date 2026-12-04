// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/oauth.dart';
import '../model/calendar.dart';
import '../model/calendar_color.dart';
import '../model/calendar_event.dart';
import '../model/calendar_provider.dart';
import '../model/series.dart';
import '../time/recurrence.dart';
import 'html_text.dart';
import 'remembered.dart';

const _api = 'https://www.googleapis.com/calendar/v3';

/// Google Calendar API v3 for one signed-in account. Event ids carry their
/// calendar, as `<calendar id, URI-encoded>/<event id>`.
class GoogleCalendarProvider
    implements CalendarProvider, FindsInvitations, MovesEvents, EditsSeries {
  GoogleCalendarProvider({
    required this.accountId,
    required this.accessToken,
    this.rejectToken,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  static const scopes = [
    'https://www.googleapis.com/auth/calendar.events',
    'https://www.googleapis.com/auth/calendar.calendarlist.readonly',
  ];

  /// [ios] is for an iOS client, which has no secret and redirects to its
  /// reversed client ID.
  static final revocationEndpoint = Uri.parse(
    'https://oauth2.googleapis.com/revoke',
  );

  static OAuthClient oauthClient({
    required String clientId,
    String? clientSecret,
    bool ios = false,
  }) => OAuthClient(
    authorizationEndpoint: Uri.parse(
      'https://accounts.google.com/o/oauth2/v2/auth',
    ),
    tokenEndpoint: Uri.parse('https://oauth2.googleapis.com/token'),
    revocationEndpoint: revocationEndpoint,
    clientId: clientId,
    clientSecret: clientSecret,
    scopes: scopes,
    extraAuthorizationParameters: const {
      'access_type': 'offline',
      'prompt': 'consent',
    },
    redirectUri: ios
        ? Uri.parse('${clientId.split('.').reversed.join('.')}:/oauth2redirect')
        : null,
  );

  /// The account's email address.
  @override
  final String accountId;

  /// A valid access token, refreshed by the caller as needed.
  final Future<String> Function() accessToken;

  /// Told of a token Google refused, before the request is sent once more
  /// with a new one; without it a refusal surfaces.
  final Future<void> Function(String token)? rejectToken;
  final http.Client _http;

  /// The calendar list [listCalendars] read last, which [listEvents] reuses.
  late final _calendarList = Remembered(_calendarEntries);

  /// The id of the primary calendar, which is the account's email address.
  Future<String> primaryCalendarId() async {
    final entries = await _calendarEntries();
    return entries.firstWhere((c) => c['primary'] == true)['id']! as String;
  }

  @override
  Future<List<Calendar>> listCalendars() async => [
    for (final c in await _calendarList(fresh: true))
      Calendar(
        id: c['id']! as String,
        accountId: accountId,
        name: (c['summaryOverride'] ?? c['summary'] ?? c['id'])! as String,
        writable: _writable(c),
        color: parseCalendarColor(c['backgroundColor'] as String?),
      ),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(
    DateTime fromUtc,
    DateTime toUtc,
  ) async {
    final selected = [
      for (final c in await _calendarList())
        if (c['selected'] == true) (c['id']! as String, _writable(c)),
    ];
    final perCalendar = await Future.wait([
      for (final (calendarId, writable) in selected)
        _pages('$_api/calendars/${Uri.encodeComponent(calendarId)}/events', {
          'singleEvents': 'true',
          'timeMin': _rfc3339(fromUtc),
          'timeMax': _rfc3339(toUtc),
          'maxResults': '2500',
        }).then(
          (items) => [
            for (final item in items)
              if (item['status'] != 'cancelled')
                _event(calendarId, item, writable: writable),
          ],
        ),
    ]);
    return [for (final events in perCalendar) ...events];
  }

  @override
  Future<CalendarEvent?> findInvitation(
    String uid, {
    DateTime? occurrence,
  }) async {
    for (final c in await _calendarEntries()) {
      if (c['selected'] != true) continue;
      final calendarId = c['id']! as String;
      final items = await _pages(
        '$_api/calendars/${Uri.encodeComponent(calendarId)}/events',
        {'iCalUID': uid, if (occurrence != null) 'singleEvents': 'true'},
      );
      for (final item in items) {
        if (item['status'] == 'cancelled') continue;
        if (occurrence != null &&
            switch (item['originalStartTime']) {
              final Map<String, Object?> original =>
                _instant(original) != occurrence,
              _ => true,
            }) {
          continue;
        }
        return _event(calendarId, item, writable: _writable(c));
      }
    }
    return null;
  }

  @override
  Future<CalendarEvent> getEvent(String id) async {
    final (calendarId, eventId) = _split(id);
    final [entry, item] = await Future.wait([
      _send(
        'GET',
        Uri.parse(
          '$_api/users/me/calendarList/${Uri.encodeComponent(calendarId)}',
        ),
        notify: false,
      ),
      _send('GET', _events(calendarId, eventId), notify: false),
    ]);
    return _event(calendarId, item, writable: _writable(entry));
  }

  @override
  Future<CalendarEvent> createEvent(NewEvent event) async {
    final item = await _send(
      'POST',
      _events(event.calendarId),
      body: {
        ..._contentFields(event.content),
        'description': ?event.content.describe(),
        'attendees': [
          for (final email in event.content.attendeeEmails) {'email': email},
        ],
        if (event.recurrence case final r?) 'recurrence': [r.toRrule()],
      },
    );
    return _event(event.calendarId, item);
  }

  @override
  Future<CalendarEvent> updateEvent(String id, EventContent content) =>
      _patch(id, content, times: true);

  @override
  Future<SeriesRule> seriesRule(String seriesId, {DateTime? atUtc}) async {
    final (calendarId, eventId) = _split(seriesId);
    final url = _events(calendarId, eventId);
    final master = await _send('GET', url, notify: false);
    final instances = await _pages('$url/instances', {
      'showDeleted': 'true',
      'timeMax': _rfc3339(
        (atUtc ?? DateTime.now().toUtc()).add(const Duration(days: 730)),
      ),
    });
    final start = master['start']! as Map<String, Object?>;
    final startUtc = _instant(start);
    final zone = switch (start['timeZone']) {
      final String z when z != 'UTC' && z != 'Etc/UTC' => z,
      _ => null,
    };
    final rules = [
      for (final line
          in (master['recurrence'] as List? ?? const []).cast<String>())
        if (!line.startsWith('EXDATE')) line,
    ];
    DateTime original(Map<String, Object?> i) =>
        _instant(i['originalStartTime']! as Map<String, Object?>);
    return SeriesRule(
      startUtc: startUtc,
      endUtc: _instant(master['end']! as Map<String, Object?>),
      recurrence: rules.length == 1 && rules.single.startsWith('RRULE:')
          ? writableRule(
              rules.single,
              firstStartUtc: startUtc,
              zone: zone,
              nextStartUtc: atUtc,
            )
          : null,
      zone: zone,
      cancelled: {
        for (final i in instances)
          if (i['status'] == 'cancelled') original(i),
      },
      changed: {
        for (final i in instances)
          if (i['status'] != 'cancelled' &&
              (_instant(i['start']! as Map<String, Object?>) != original(i) ||
                  i['summary'] != master['summary']))
            original(i),
      },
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
    final url = _events(calendarId, eventId);
    final current = await _send('GET', url, notify: false);
    final kept = {
      for (final a in _attendeesOf(current)) a['email']! as String: a,
    };
    final self = kept.values.where((a) => a['self'] == true);
    final item = await _send(
      'PATCH',
      url,
      body: {
        'summary': content.title,
        if (times) ..._times(content),
        'location': content.location,
        if (content.describe(serviceLink: _serviceLink(current))
            case final description
            when !sameDescription(description, _text(current['description'])))
          'description': description,
        'attendees': [
          ...self,
          for (final email in content.attendeeEmails)
            if (kept[email]?['self'] != true) kept[email] ?? {'email': email},
        ],
        if (recurrence != null) 'recurrence': [recurrence.toRrule()],
      },
    );
    return _event(calendarId, item);
  }

  @override
  Future<void> respond(String id, Response response) async {
    final (calendarId, eventId) = _split(id);
    final url = _events(calendarId, eventId);
    final current = await _send('GET', url, notify: false);
    final status = switch (response) {
      Response.accepted => 'accepted',
      Response.tentative => 'tentative',
      Response.declined => 'declined',
    };
    await _send(
      'PATCH',
      url,
      body: {
        'attendees': [
          for (final a in _attendeesOf(current))
            a['self'] == true ? {...a, 'responseStatus': status} : a,
        ],
      },
    );
  }

  @override
  Future<void> moveEvent(String id, String toCalendarId) async {
    final (calendarId, eventId) = _split(id);
    await _send(
      'POST',
      Uri.parse(
        '${_events(calendarId, eventId)}/move',
      ).replace(queryParameters: {'destination': toCalendarId}),
      notify: false,
    );
  }

  @override
  Future<void> cancelEvent(String id) async {
    final (calendarId, eventId) = _split(id);
    await _send('DELETE', _events(calendarId, eventId));
  }

  @override
  Future<void> cancelOccurrence(
    String seriesId,
    DateTime occurrenceStartUtc,
  ) async {
    final (calendarId, recurringId) = _split(seriesId);
    final instances = await _send(
      'GET',
      Uri.parse('${_events(calendarId, recurringId)}/instances').replace(
        queryParameters: {
          'timeMin': _rfc3339(occurrenceStartUtc),
          'timeMax': _rfc3339(
            occurrenceStartUtc.add(const Duration(minutes: 1)),
          ),
        },
      ),
      notify: false,
    );
    for (final item
        in (instances['items'] as List? ?? const [])
            .cast<Map<String, Object?>>()) {
      if (_instant(item['start']! as Map<String, Object?>) ==
          occurrenceStartUtc) {
        await _send('DELETE', _events(calendarId, item['id']! as String));
        return;
      }
    }
    throw ProviderException(
      404,
      'No occurrence at ${_rfc3339(occurrenceStartUtc)}',
    );
  }

  Uri _events(String calendarId, [String? eventId]) => Uri.parse(
    '$_api/calendars/${Uri.encodeComponent(calendarId)}/events'
    '${eventId == null ? '' : '/${Uri.encodeComponent(eventId)}'}',
  );

  Map<String, Object?> _contentFields(EventContent content) => {
    'summary': content.title,
    ..._times(content),
    'location': ?content.location,
  };

  Map<String, Object?> _times(EventContent content) => {
    'start': {'dateTime': _rfc3339(content.startUtc), 'timeZone': 'UTC'},
    'end': {'dateTime': _rfc3339(content.endUtc), 'timeZone': 'UTC'},
  };

  Future<List<Map<String, Object?>>> _calendarEntries() =>
      _pages('$_api/users/me/calendarList', const {});

  /// [writable] tells the user's own events and invitations from those on a
  /// calendar the user only reads, such as a subscribed feed, whose
  /// organizer Google also marks as `self`.
  CalendarEvent _event(
    String calendarId,
    Map<String, Object?> item, {
    bool writable = true,
  }) {
    final start = item['start']! as Map<String, Object?>;
    final end = item['end']! as Map<String, Object?>;
    final organizer = item['organizer'] as Map<String, Object?>? ?? const {};
    final organizerEmail = (organizer['email'] as String?)?.toLowerCase();
    final attendees = [
      for (final a
          in (item['attendees'] as List? ?? const [])
              .cast<Map<String, Object?>>())
        if (a['resource'] != true &&
            a['organizer'] != true &&
            (a['email'] as String?)?.toLowerCase() != organizerEmail)
          a,
    ];
    final self = attendees.where((a) => a['self'] == true).firstOrNull;
    final userIsOrganizer = writable && organizer['self'] == true;
    final eventId = item['id']! as String;
    final description = readDescription(
      _text(item['description']),
      link: _serviceLink(item),
    );
    return CalendarEvent(
      providerId: '${Uri.encodeComponent(calendarId)}/$eventId',
      accountId: accountId,
      calendarId: calendarId,
      seriesId: switch (item['recurringEventId']) {
        final String recurringId =>
          '${Uri.encodeComponent(calendarId)}/$recurringId',
        _ => null,
      },
      title: item['summary'] as String? ?? '',
      startUtc: _instant(start),
      endUtc: _instant(end),
      allDay: start.containsKey('date'),
      organizerEmail: organizer['email'] as String?,
      userIsOrganizer: userIsOrganizer,
      userIsInvited: writable && !userIsOrganizer && self != null,
      userResponse: switch (self?['responseStatus']) {
        'accepted' => Response.accepted,
        'tentative' => Response.tentative,
        'declined' => Response.declined,
        _ => null,
      },
      attendees: [
        for (final a in attendees)
          Attendee(
            email: a['email']! as String,
            name: a['displayName'] as String?,
            status: switch (a['responseStatus']) {
              'accepted' => AttendeeStatus.accepted,
              'tentative' => AttendeeStatus.tentative,
              'declined' => AttendeeStatus.declined,
              _ => AttendeeStatus.needsAction,
            },
          ),
      ],
      location: item['location'] as String?,
      onlineMeetingUrl: description.link,
      notes: description.notes,
      notesFormatted: isFormatted(item['description'] as String? ?? ''),
    );
  }

  Future<List<Map<String, Object?>>> _pages(
    String url,
    Map<String, String> query,
  ) async {
    final items = <Map<String, Object?>>[];
    String? pageToken;
    do {
      final page = await _send(
        'GET',
        Uri.parse(
          url,
        ).replace(queryParameters: {...query, 'pageToken': ?pageToken}),
        notify: false,
      );
      items.addAll(
        (page['items'] as List? ?? const []).cast<Map<String, Object?>>(),
      );
      pageToken = page['nextPageToken'] as String?;
    } while (pageToken != null);
    return items;
  }

  /// Sends a request; a change asks Google to notify the attendees.
  Future<Map<String, Object?>> _send(
    String method,
    Uri url, {
    Map<String, Object?>? body,
    bool notify = true,
  }) async {
    final target = notify
        ? url.replace(
            queryParameters: {...url.queryParameters, 'sendUpdates': 'all'},
          )
        : url;
    Future<http.Response> sendWith(String token) async {
      final request = http.Request(method, target)
        ..headers['authorization'] = 'Bearer $token';
      if (body != null) {
        request
          ..headers['content-type'] = 'application/json'
          ..body = jsonEncode(body);
      }
      return http.Response.fromStream(await _http.send(request));
    }

    final token = await accessToken();
    var response = await sendWith(token);
    final reject = rejectToken;
    if (response.statusCode == 401 && reject != null) {
      await reject(token);
      response = await sendWith(await accessToken());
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
}

/// `2026-03-13T15:00:00Z`
String _rfc3339(DateTime t) =>
    '${t.toUtc().toIso8601String().split('.').first.replaceAll('Z', '')}Z';

/// A Google start or end: `dateTime` with an offset is converted to UTC;
/// a `date` is that date as a UTC day.
DateTime _instant(Map<String, Object?> time) {
  if (time['dateTime'] case final String dateTime) {
    return DateTime.parse(dateTime).toUtc();
  }
  final date = DateTime.parse(time['date']! as String);
  return DateTime.utc(date.year, date.month, date.day);
}

/// The meeting link Google keeps in its own fields.
String? _serviceLink(Map<String, Object?> item) =>
    item['hangoutLink'] as String? ?? _videoEntryPoint(item);

/// [description] as text: Google Calendar writes HTML, and Unitempo text.
String? _text(Object? description) => switch (description) {
  final String html when looksLikeHtml(html) => htmlText(html),
  _ => description as String?,
};

String? _videoEntryPoint(Map<String, Object?> item) {
  final conference = item['conferenceData'] as Map<String, Object?>?;
  final entryPoints = (conference?['entryPoints'] as List? ?? const [])
      .cast<Map<String, Object?>>();
  return entryPoints
          .where((e) => e['entryPointType'] == 'video')
          .firstOrNull?['uri']
      as String?;
}

bool _writable(Map<String, Object?> calendarEntry) =>
    calendarEntry['accessRole'] == 'owner' ||
    calendarEntry['accessRole'] == 'writer';

(String, String) _split(String id) {
  final slash = id.indexOf('/');
  return (Uri.decodeComponent(id.substring(0, slash)), id.substring(slash + 1));
}

List<Map<String, Object?>> _attendeesOf(Map<String, Object?> item) =>
    (item['attendees'] as List? ?? const []).cast<Map<String, Object?>>();
