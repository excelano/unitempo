// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

const _me = 'me@example.com';
const _team = 'team@group.calendar.google.com';
const _feed = 'feed@import.calendar.google.com';

final _calendarList = [
  {
    'items': [
      {
        'id': _me,
        'summary': _me,
        'accessRole': 'owner',
        'primary': true,
        'selected': true,
      },
      {
        'id': 'hidden@group.calendar.google.com',
        'summary': 'Hidden',
        'accessRole': 'owner',
      },
    ],
    'nextPageToken': 'p2',
  },
  {
    'items': [
      {
        'id': _team,
        'summary': 'Team',
        'summaryOverride': 'Team (shared)',
        'accessRole': 'reader',
        'selected': true,
      },
      {
        'id': _feed,
        'summary': 'School',
        'accessRole': 'reader',
        'selected': true,
      },
    ],
  },
];

final _feedEvents = [
  {
    'items': [
      {
        'id': 'feed1',
        'summary': 'Open House',
        'start': {'dateTime': '2026-03-13T23:30:00Z'},
        'end': {'dateTime': '2026-03-14T01:30:00Z'},
        'organizer': {'email': _feed, 'self': true},
        'attendees': [
          {'email': _me, 'self': true, 'responseStatus': 'needsAction'},
        ],
      },
    ],
  },
];

final _primaryEvents = [
  {
    'items': [
      {
        'id': 'plain1',
        'status': 'confirmed',
        'summary': 'Focus',
        'start': {
          'dateTime': '2026-03-12T19:00:00-05:00',
          'timeZone': 'America/Chicago',
        },
        'end': {'dateTime': '2026-03-12T20:00:00-05:00'},
        'organizer': {'email': _me, 'self': true},
        'creator': {'email': _me, 'self': true},
      },
      {'id': 'gone', 'status': 'cancelled'},
    ],
    'nextPageToken': 'e2',
  },
  {
    'items': [
      {
        'id': 'invite1_20260313T150000Z',
        'recurringEventId': 'invite1',
        'summary': 'Roadmap',
        'start': {'dateTime': '2026-03-13T15:00:00Z'},
        'end': {'dateTime': '2026-03-13T16:00:00Z'},
        'organizer': {'email': 'aroha@example.co.nz', 'displayName': 'Aroha'},
        'attendees': [
          {
            'email': 'aroha@example.co.nz',
            'organizer': true,
            'responseStatus': 'accepted',
          },
          {'email': _me, 'self': true, 'responseStatus': 'needsAction'},
          {
            'email': 'room@resource.calendar.google.com',
            'resource': true,
            'responseStatus': 'accepted',
          },
        ],
        'hangoutLink': 'https://meet.google.com/abc-defg-hij',
        'location': 'Online',
      },
      {
        'id': 'holiday',
        'summary': 'Thanksgiving',
        'start': {'date': '2026-11-26'},
        'end': {'date': '2026-11-27'},
        'organizer': {'email': _me, 'self': true},
      },
    ],
  },
];

final _teamEvents = [
  {
    'items': [
      {
        'id': 'team1',
        'summary': 'Release',
        'start': {'dateTime': '2026-03-13T08:00:00+01:00'},
        'end': {'dateTime': '2026-03-13T09:00:00+01:00'},
        'organizer': {'email': 'lena@example.de'},
        'attendees': [
          {
            'email': 'lena@example.de',
            'organizer': true,
            'responseStatus': 'accepted',
          },
          {'email': 'ops@example.com', 'responseStatus': 'tentative'},
        ],
      },
    ],
  },
];

void main() {
  late List<http.Request> requests;

  GoogleCalendarProvider provider() {
    requests = [];
    final client = MockClient((request) async {
      requests.add(request);
      expect(request.headers['authorization'], 'Bearer token-1');
      final path = request.url.path;
      final page = request.url.queryParameters['pageToken'];
      final pages = path.endsWith('/users/me/calendarList')
          ? _calendarList
          : path.endsWith('/calendars/${Uri.encodeComponent(_me)}/events')
          ? _primaryEvents
          : path.endsWith('/calendars/${Uri.encodeComponent(_team)}/events')
          ? _teamEvents
          : path.endsWith('/calendars/${Uri.encodeComponent(_feed)}/events')
          ? _feedEvents
          : null;
      if (pages == null) return http.Response('{}', 404);
      final index = page == null ? 0 : int.parse(page.substring(1)) - 1;
      return http.Response(
        jsonEncode(pages[index]),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    return GoogleCalendarProvider(
      accountId: _me,
      accessToken: () async => 'token-1',
      httpClient: client,
    );
  }

  test('calendars across pages, writable by access role', () async {
    final calendars = await provider().listCalendars();
    expect(
      [for (final c in calendars) (c.id, c.name, c.writable)],
      [
        (_me, _me, true),
        ('hidden@group.calendar.google.com', 'Hidden', true),
        (_team, 'Team (shared)', false),
        (_feed, 'School', false),
      ],
    );
  });

  test('primary calendar id names the account', () async {
    expect(await provider().primaryCalendarId(), _me);
  });

  group('events', () {
    late List<CalendarEvent> events;
    late GoogleCalendarProvider google;
    setUp(() async {
      google = provider();
      events = await google.listEvents(
        DateTime.utc(2026, 3, 1),
        DateTime.utc(2026, 12, 1),
      );
    });
    CalendarEvent byTitle(String t) => events.firstWhere((e) => e.title == t);

    test('reads only selected calendars, expanded, in the range', () {
      final eventRequests = requests
          .where((r) => r.url.path.endsWith('/events'))
          .toList();
      expect(
        eventRequests
            .map((r) => Uri.decodeComponent(r.url.pathSegments[3]))
            .toSet(),
        {_me, _team, _feed},
      );
      final q = eventRequests.first.url.queryParameters;
      expect(q['singleEvents'], 'true');
      expect(q['timeMin'], '2026-03-01T00:00:00Z');
      expect(q['timeMax'], '2026-12-01T00:00:00Z');
      expect(
        events.map((e) => e.title),
        unorderedEquals([
          'Focus',
          'Roadmap',
          'Thanksgiving',
          'Release',
          'Open House',
        ]),
      );
    });

    test('times arrive as UTC whatever zone the event was made in', () {
      final focus = byTitle('Focus');
      expect(focus.startUtc, DateTime.utc(2026, 3, 13, 0));
      expect(focus.startUtc.isUtc, isTrue);
      expect(byTitle('Release').startUtc, DateTime.utc(2026, 3, 13, 7));
    });

    test('the user\'s own plain event', () {
      final focus = byTitle('Focus');
      expect(focus.userIsOrganizer, isTrue);
      expect(focus.isPlain, isTrue);
      expect(focus.calendarId, _me);
      expect(focus.accountId, _me);
    });

    test('an invitation awaiting an answer, from a series', () {
      final roadmap = byTitle('Roadmap');
      expect(roadmap.isInvitation, isTrue);
      expect(roadmap.awaitingAnswer, isTrue);
      expect(roadmap.seriesId, '${Uri.encodeComponent(_me)}/invite1');
      expect(roadmap.organizerEmail, 'aroha@example.co.nz');
      expect(roadmap.onlineMeetingUrl, 'https://meet.google.com/abc-defg-hij');
      expect(roadmap.location, 'Online');
      expect(
        [for (final a in roadmap.attendees) (a.email, a.status)],
        [
          ('aroha@example.co.nz', AttendeeStatus.accepted),
          (_me, AttendeeStatus.needsAction),
        ],
      );
    });

    test('an all-day event keeps its dates as UTC days', () {
      final holiday = byTitle('Thanksgiving');
      expect(holiday.allDay, isTrue);
      expect(holiday.startUtc, DateTime.utc(2026, 11, 26));
      expect(holiday.endUtc, DateTime.utc(2026, 11, 27));
    });

    test('an event on a shared calendar is not an invitation', () {
      final release = byTitle('Release');
      expect(release.userIsOrganizer, isFalse);
      expect(release.userIsInvited, isFalse);
      expect(release.awaitingAnswer, isFalse);
    });

    test('an event on a subscribed calendar is not the user\'s own', () {
      final openHouse = byTitle('Open House');
      expect(openHouse.userIsOrganizer, isFalse);
      expect(openHouse.isPlain, isFalse);
      expect(openHouse.isInvitation, isFalse);
    });

    test('getEvent finds an event by its provider id', () async {
      final roadmap = byTitle('Roadmap');
      requests.clear();
      final client = MockClient((request) async {
        if (request.url.path ==
            '/calendar/v3/users/me/calendarList/${Uri.encodeComponent(_me)}') {
          return http.Response(
            jsonEncode((_calendarList[0]['items']! as List).first),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        expect(
          request.url.path,
          '/calendar/v3/calendars/${Uri.encodeComponent(_me)}/events/invite1_20260313T150000Z',
        );
        return http.Response(
          jsonEncode((_primaryEvents[1]['items']! as List).first),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final fresh = await GoogleCalendarProvider(
        accountId: _me,
        accessToken: () async => 'token-1',
        httpClient: client,
      ).getEvent(roadmap.providerId);
      expect(fresh.title, 'Roadmap');
      expect(fresh.providerId, roadmap.providerId);
    });
  });

  test('a failed request raises a provider error with the status', () async {
    final google = GoogleCalendarProvider(
      accountId: _me,
      accessToken: () async => 'token-1',
      httpClient: MockClient(
        (_) async => http.Response(
          '{"error":{"code":403,"message":"Insufficient Permission"}}',
          403,
        ),
      ),
    );
    await expectLater(
      google.listCalendars(),
      throwsA(
        isA<ProviderException>()
            .having((e) => e.statusCode, 'statusCode', 403)
            .having((e) => e.message, 'message', 'Insufficient Permission'),
      ),
    );
  });
}
