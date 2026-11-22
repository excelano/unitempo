// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/oauth.dart';
import '../model/calendar.dart';
import '../model/calendar_event.dart';
import '../model/calendar_provider.dart';

const _api = 'https://www.googleapis.com/calendar/v3';

/// Google Calendar API v3 for one signed-in account. Event ids carry their
/// calendar, as `<calendar id, URI-encoded>/<event id>`.
class GoogleCalendarProvider implements CalendarProvider {
  GoogleCalendarProvider({
    required this.accountId,
    required this.accessToken,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  static const scopes = [
    'https://www.googleapis.com/auth/calendar.events',
    'https://www.googleapis.com/auth/calendar.calendarlist.readonly',
  ];

  static OAuthClient oauthClient({
    required String clientId,
    required String clientSecret,
  }) => OAuthClient(
    authorizationEndpoint: Uri.parse(
      'https://accounts.google.com/o/oauth2/v2/auth',
    ),
    tokenEndpoint: Uri.parse('https://oauth2.googleapis.com/token'),
    clientId: clientId,
    clientSecret: clientSecret,
    scopes: scopes,
    extraAuthorizationParameters: const {
      'access_type': 'offline',
      'prompt': 'consent',
    },
  );

  /// The account's email address.
  @override
  final String accountId;

  /// A valid access token, refreshed by the caller as needed.
  final Future<String> Function() accessToken;
  final http.Client _http;

  /// The id of the primary calendar, which is the account's email address.
  Future<String> primaryCalendarId() async {
    final entries = await _calendarEntries();
    return entries.firstWhere((c) => c['primary'] == true)['id']! as String;
  }

  @override
  Future<List<Calendar>> listCalendars() async => [
    for (final c in await _calendarEntries())
      Calendar(
        id: c['id']! as String,
        accountId: accountId,
        name: (c['summaryOverride'] ?? c['summary'] ?? c['id'])! as String,
        writable: c['accessRole'] == 'owner' || c['accessRole'] == 'writer',
      ),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(
    DateTime fromUtc,
    DateTime toUtc,
  ) async {
    final selected = [
      for (final c in await _calendarEntries())
        if (c['selected'] == true) c['id']! as String,
    ];
    final perCalendar = await Future.wait([
      for (final calendarId in selected)
        _pages('$_api/calendars/${Uri.encodeComponent(calendarId)}/events', {
          'singleEvents': 'true',
          'timeMin': _rfc3339(fromUtc),
          'timeMax': _rfc3339(toUtc),
          'maxResults': '2500',
        }).then(
          (items) => [
            for (final item in items)
              if (item['status'] != 'cancelled') _event(calendarId, item),
          ],
        ),
    ]);
    return [for (final events in perCalendar) ...events];
  }

  @override
  Future<CalendarEvent> getEvent(String id) async {
    final (calendarId, eventId) = _split(id);
    final item = await _get(
      Uri.parse(
        '$_api/calendars/${Uri.encodeComponent(calendarId)}/events/${Uri.encodeComponent(eventId)}',
      ),
    );
    return _event(calendarId, item);
  }

  @override
  Future<CalendarEvent> createEvent(NewEvent event) =>
      throw UnimplementedError('Google writes arrive with M4');

  @override
  Future<CalendarEvent> updateEvent(String id, EventContent content) =>
      throw UnimplementedError('Google writes arrive with M4');

  @override
  Future<void> respond(String id, Response response) =>
      throw UnimplementedError('Google writes arrive with M4');

  @override
  Future<void> cancelEvent(String id) =>
      throw UnimplementedError('Google writes arrive with M4');

  @override
  Future<void> cancelOccurrence(String seriesId, DateTime occurrenceStartUtc) =>
      throw UnimplementedError('Google writes arrive with M4');

  Future<List<Map<String, Object?>>> _calendarEntries() =>
      _pages('$_api/users/me/calendarList', const {});

  CalendarEvent _event(String calendarId, Map<String, Object?> item) {
    final start = item['start']! as Map<String, Object?>;
    final end = item['end']! as Map<String, Object?>;
    final organizer = item['organizer'] as Map<String, Object?>? ?? const {};
    final attendees = [
      for (final a
          in (item['attendees'] as List? ?? const [])
              .cast<Map<String, Object?>>())
        if (a['resource'] != true) a,
    ];
    final self = attendees.where((a) => a['self'] == true).firstOrNull;
    final userIsOrganizer = organizer['self'] == true;
    final eventId = item['id']! as String;
    return CalendarEvent(
      providerId: '${Uri.encodeComponent(calendarId)}/$eventId',
      accountId: accountId,
      calendarId: calendarId,
      seriesId: item['recurringEventId'] as String?,
      title: item['summary'] as String? ?? '',
      startUtc: _instant(start),
      endUtc: _instant(end),
      allDay: start.containsKey('date'),
      organizerEmail: organizer['email'] as String?,
      userIsOrganizer: userIsOrganizer,
      userIsInvited: !userIsOrganizer && self != null,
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
      onlineMeetingUrl:
          item['hangoutLink'] as String? ?? _videoEntryPoint(item),
    );
  }

  Future<List<Map<String, Object?>>> _pages(
    String url,
    Map<String, String> query,
  ) async {
    final items = <Map<String, Object?>>[];
    String? pageToken;
    do {
      final page = await _get(
        Uri.parse(
          url,
        ).replace(queryParameters: {...query, 'pageToken': ?pageToken}),
      );
      items.addAll(
        (page['items'] as List? ?? const []).cast<Map<String, Object?>>(),
      );
      pageToken = page['nextPageToken'] as String?;
    } while (pageToken != null);
    return items;
  }

  Future<Map<String, Object?>> _get(Uri url) async {
    final response = await _http.get(
      url,
      headers: {'authorization': 'Bearer ${await accessToken()}'},
    );
    final body = response.body.isEmpty
        ? const <String, Object?>{}
        : jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, Object?>;
    if (response.statusCode != 200) {
      final error = body['error'] as Map<String, Object?>?;
      throw ProviderException(
        response.statusCode,
        error?['message'] as String? ?? response.reasonPhrase ?? '',
      );
    }
    return body;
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

String? _videoEntryPoint(Map<String, Object?> item) {
  final conference = item['conferenceData'] as Map<String, Object?>?;
  final entryPoints = (conference?['entryPoints'] as List? ?? const [])
      .cast<Map<String, Object?>>();
  return entryPoints
          .where((e) => e['entryPointType'] == 'video')
          .firstOrNull?['uri']
      as String?;
}

(String, String) _split(String id) {
  final slash = id.indexOf('/');
  return (Uri.decodeComponent(id.substring(0, slash)), id.substring(slash + 1));
}
