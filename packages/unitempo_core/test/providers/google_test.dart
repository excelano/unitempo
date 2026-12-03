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
        'backgroundColor': '#9fe1e7',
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
        'description':
            'Agenda:<br>1. Numbers<br><br><b>Bring</b> the&nbsp;draft &amp; '
            '<a href="https://docs.example.com/d">the plan</a>.'
            '<ul><li>One</li><li>Two</li></ul>',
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
        'description':
            'Questions first.\n\nhttps://meet.google.com/abc-defg-hij',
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
    expect(
      [for (final c in calendars) c.color],
      [0xFF9FE1E7, null, null, null],
    );
  });

  test('events reuse the calendar list until the calendars are listed '
      'again', () async {
    final google = provider();
    final (from, to) = (DateTime.utc(2026, 3, 1), DateTime.utc(2026, 4, 1));
    int listReads() =>
        requests.where((r) => r.url.path.endsWith('/calendarList')).length;
    await google.listEvents(from, to);
    await google.listEvents(from, to);
    expect(listReads(), 2, reason: 'two pages, read once');
    await google.listCalendars();
    await google.listEvents(from, to);
    expect(listReads(), 4);
  });

  test('primary calendar id names the account', () async {
    expect(await provider().primaryCalendarId(), _me);
  });

  group('a rejected token', () {
    late List<String> sent;
    late List<String> rejected;

    GoogleCalendarProvider rejecting({
      required Set<String> refused,
      bool handBack = true,
    }) {
      sent = [];
      rejected = [];
      final tokens = ['stale', 'fresh'];
      final client = MockClient((request) async {
        final token = request.headers['authorization']!.substring(7);
        sent.add(token);
        if (refused.contains(token)) return http.Response('{}', 401);
        return http.Response(
          jsonEncode({..._calendarList.first}..remove('nextPageToken')),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      return GoogleCalendarProvider(
        accountId: _me,
        accessToken: () async => tokens.removeAt(0),
        rejectToken: handBack ? (token) async => rejected.add(token) : null,
        httpClient: client,
      );
    }

    test('is handed back and the request sent once more', () async {
      final google = rejecting(refused: {'stale'});
      expect(await google.primaryCalendarId(), _me);
      expect(rejected, ['stale']);
      expect(sent, ['stale', 'fresh']);
    });

    test('is not retried without rejectToken', () async {
      final google = rejecting(refused: {'stale'}, handBack: false);
      await expectLater(
        google.primaryCalendarId(),
        throwsA(
          isA<ProviderException>().having((e) => e.statusCode, 'status', 401),
        ),
      );
      expect(sent, ['stale']);
    });

    test('a second 401 surfaces', () async {
      final google = rejecting(refused: {'stale', 'fresh'});
      await expectLater(
        google.primaryCalendarId(),
        throwsA(
          isA<ProviderException>().having((e) => e.statusCode, 'status', 401),
        ),
      );
      expect(sent, ['stale', 'fresh']);
      expect(rejected, ['stale']);
    });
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

    test('notes are the description as text, without the meeting link', () {
      expect(
        byTitle('Focus').notes,
        'Agenda:\n1. Numbers\n\nBring the draft & '
        'the plan (https://docs.example.com/d).\n- One\n- Two',
      );
      expect(byTitle('Focus').notesFormatted, isTrue);
      expect(byTitle('Roadmap').notes, 'Questions first.');
      expect(byTitle('Roadmap').notesFormatted, isFalse);
      expect(byTitle('Thanksgiving').notes, isNull);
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
        [(_me, AttendeeStatus.needsAction)],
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

  group('finding an invitation sent to the account', () {
    final requests = <http.Request>[];
    GoogleCalendarProvider google() {
      requests.clear();
      final client = MockClient((request) async {
        requests.add(request);
        final path = request.url.path;
        final query = request.url.queryParameters;
        Object body;
        if (path.endsWith('/calendarList')) {
          body = {
            'items': [
              {
                'id': _me,
                'accessRole': 'owner',
                'primary': true,
                'selected': true,
              },
              {'id': _team, 'accessRole': 'reader', 'selected': true},
            ],
          };
        } else if (path.contains(Uri.encodeComponent(_me)) &&
            query['iCalUID'] == 'weekly@contoso.com') {
          body = {
            'items': query['singleEvents'] == 'true'
                ? [
                    for (final day in ['11', '18'])
                      {
                        'id': 'w1_202612${day}T160000Z',
                        'recurringEventId': 'w1',
                        'status': day == '18' ? 'cancelled' : 'confirmed',
                        'summary': 'Weekly',
                        'start': {'dateTime': '2026-12-${day}T16:00:00Z'},
                        'end': {'dateTime': '2026-12-${day}T16:30:00Z'},
                        'originalStartTime': {
                          'dateTime': '2026-12-${day}T16:00:00Z',
                        },
                        'organizer': {'email': 'test@contoso.example'},
                        'attendees': [
                          {
                            'email': _me,
                            'self': true,
                            'responseStatus': 'accepted',
                          },
                        ],
                      },
                  ]
                : [
                    {
                      'id': 'w1',
                      'summary': 'Weekly',
                      'start': {'dateTime': '2026-12-11T16:00:00Z'},
                      'end': {'dateTime': '2026-12-11T16:30:00Z'},
                      'recurrence': ['RRULE:FREQ=WEEKLY;COUNT=3'],
                      'organizer': {'email': 'test@contoso.example'},
                      'attendees': [
                        {
                          'email': _me,
                          'self': true,
                          'responseStatus': 'accepted',
                        },
                      ],
                    },
                  ],
          };
        } else {
          body = {'items': []};
        }
        return http.Response(
          jsonEncode(body),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      return GoogleCalendarProvider(
        accountId: _me,
        accessToken: () async => 'token',
        httpClient: client,
      );
    }

    test('the event with the UID, in the calendar that holds it', () async {
      final found = await google().findInvitation('weekly@contoso.com');
      expect(found?.title, 'Weekly');
      expect(found?.providerId, '${Uri.encodeComponent(_me)}/w1');
      expect(found?.isInvitation, isTrue);
      expect(
        requests
            .where((r) => r.url.queryParameters['iCalUID'] != null)
            .map((r) => r.url.queryParameters['iCalUID'])
            .toSet(),
        {'weekly@contoso.com'},
      );
    });

    test('the occurrence a message names', () async {
      final found = await google().findInvitation(
        'weekly@contoso.com',
        occurrence: DateTime.utc(2026, 12, 11, 16),
      );
      expect(found?.startUtc, DateTime.utc(2026, 12, 11, 16));
      expect(found?.seriesId, '${Uri.encodeComponent(_me)}/w1');
    });

    test('none for an unknown UID or an occurrence Google removed', () async {
      expect(await google().findInvitation('other@contoso.com'), isNull);
      expect(
        await google().findInvitation(
          'weekly@contoso.com',
          occurrence: DateTime.utc(2026, 12, 18, 16),
        ),
        isNull,
      );
    });
  });
}
