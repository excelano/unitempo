// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

const _me = 'me@contoso.com';
const _main = 'AAMkCal=';
const _shared = 'AAMkShared=';
final _mainId = Uri.encodeComponent(_main);
final _sharedId = Uri.encodeComponent(_shared);

/// A fake Graph that records requests and answers from [routes], keyed by
/// `METHOD path`.
class FakeGraph {
  FakeGraph(this.routes);

  final Map<String, Object? Function(http.Request)> routes;
  final requests = <http.Request>[];

  late final client = MockClient((request) async {
    requests.add(request);
    final route = routes['${request.method} ${request.url.path}'];
    if (route == null) {
      return http.Response(
        '{"error":{"code":"ErrorItemNotFound","message":"no route"}}',
        404,
      );
    }
    final body = route(request);
    return body == null
        ? http.Response('', 202)
        : http.Response(
            jsonEncode(body),
            body is Map && body.containsKey('id') && request.method == 'POST'
                ? 201
                : 200,
            headers: {'content-type': 'application/json'},
          );
  });

  MicrosoftCalendarProvider provider() => MicrosoftCalendarProvider(
    accountId: _me,
    accessToken: () async => 'token-1',
    httpClient: client,
  );

  Map<String, Object?> bodyOf(String method) =>
      jsonDecode(requests.lastWhere((r) => r.method == method).body)
          as Map<String, Object?>;
}

const _v = '/v1.0/me';

Map<String, Object?> _time(String utc) => {
  'dateTime': '$utc.0000000',
  'timeZone': 'UTC',
};

Map<String, Object?> _person(String address, [String? name]) => {
  'emailAddress': {'address': address, 'name': ?name},
};

void main() {
  final start = DateTime.utc(2026, 3, 13, 15);
  final end = DateTime.utc(2026, 3, 13, 16);

  group('the OAuth client', () {
    test('signs in through the common endpoint on localhost', () {
      final client = MicrosoftCalendarProvider.oauthClient(clientId: 'cid');
      expect(
        client.authorizationEndpoint.toString(),
        'https://login.microsoftonline.com/common/oauth2/v2.0/authorize',
      );
      expect(client.clientSecret, isNull);
      expect(client.loopbackHost, 'localhost');
      expect(client.scopes, contains('offline_access'));
      expect(
        client.scopes,
        contains('https://graph.microsoft.com/Calendars.ReadWrite'),
      );
    });
  });

  group('reading', () {
    final calendars = {
      'GET $_v/calendars': (http.Request r) =>
          r.url.queryParameters.containsKey(r'$skiptoken')
          ? {
              'value': [
                {
                  'id': _shared,
                  'name': 'Team',
                  'canEdit': false,
                  'hexColor': '',
                  'owner': {'address': 'boss@contoso.com'},
                },
              ],
            }
          : {
              'value': [
                {
                  'id': _main,
                  'name': 'Calendar',
                  'canEdit': true,
                  'isDefaultCalendar': true,
                  'hexColor': '#4a8bd6',
                  'owner': {'address': _me, 'name': 'Me'},
                },
              ],
              '@odata.nextLink':
                  'https://graph.microsoft.com/v1.0/me/calendars?\$skiptoken=p2',
            },
    };

    test('lists every calendar across pages', () async {
      final graph = FakeGraph(calendars);
      final list = await graph.provider().listCalendars();
      expect(
        [for (final c in list) (c.id, c.name, c.writable)],
        [(_main, 'Calendar', true), (_shared, 'Team', false)],
      );
      expect([for (final c in list) c.color], [0xFF4A8BD6, null]);
      expect(list.first.accountId, _me);
      expect(graph.requests.first.headers['authorization'], 'Bearer token-1');
    });

    test('events reuse the calendar list until the calendars are listed '
        'again', () async {
      final graph = FakeGraph({
        ...calendars,
        'GET $_v/calendars/$_mainId/calendarView': (_) => {'value': []},
        'GET $_v/calendars/$_sharedId/calendarView': (_) => {'value': []},
      });
      final outlook = graph.provider();
      int listReads() =>
          graph.requests.where((r) => r.url.path == '$_v/calendars').length;
      await outlook.listEvents(start, end);
      await outlook.listEvents(start, end);
      expect(listReads(), 2, reason: 'two pages, read once');
      await outlook.listCalendars();
      await outlook.listEvents(start, end);
      expect(listReads(), 4);
    });

    test('the account address is the default calendar\'s owner', () async {
      final graph = FakeGraph({
        'GET $_v/calendar': (_) => {
          'id': _main,
          'owner': {'address': _me, 'name': 'Me'},
        },
      });
      expect(await graph.provider().accountAddress(), _me);
    });

    test('reads each calendar\'s view in UTC', () async {
      final graph = FakeGraph({
        ...calendars,
        'GET $_v/calendars/$_mainId/calendarView': (r) => {
          'value': [
            {
              'id': 'plain1',
              'subject': 'Focus',
              'start': _time('2026-03-13T00:00:00'),
              'end': _time('2026-03-13T01:00:00'),
              'isOrganizer': true,
              'organizer': _person(_me),
              'responseStatus': {'response': 'organizer'},
              'attendees': [],
              'location': {'displayName': ''},
              'type': 'singleInstance',
            },
            {
              'id': 'invite1',
              'subject': 'Planning',
              'start': _time('2026-03-13T15:00:00'),
              'end': _time('2026-03-13T16:00:00'),
              'isOrganizer': false,
              'organizer': _person('maria@example.com', 'Maria'),
              'responseStatus': {'response': 'notResponded'},
              'attendees': [
                {
                  ..._person('Maria@example.com', 'Maria'),
                  'type': 'required',
                  'status': {'response': 'none'},
                },
                {
                  ..._person(_me),
                  'type': 'required',
                  'status': {'response': 'none'},
                },
                {
                  ..._person('jon@example.org', 'Jon'),
                  'type': 'optional',
                  'status': {'response': 'tentativelyAccepted'},
                },
                {
                  ..._person('room4@contoso.com'),
                  'type': 'resource',
                  'status': {'response': 'accepted'},
                },
              ],
              'location': {'displayName': 'Room 4'},
              'onlineMeeting': {'joinUrl': 'https://teams.example.com/l/x'},
              'body': {
                'contentType': 'html',
                'content':
                    '<html><head><style>P {margin:0;}</style></head><body>'
                    '<div><b>Numbers</b> first.</div><div><br></div>'
                    '<div>Join: <a href="https://teams.example.com/l/x">'
                    'https://teams.example.com/l/x</a></div></body></html>',
              },
              'type': 'occurrence',
              'seriesMasterId': 'master1',
            },
            {
              'id': 'gone',
              'isCancelled': true,
              'subject': 'Cancelled',
              'start': _time('2026-03-13T17:00:00'),
              'end': _time('2026-03-13T18:00:00'),
            },
            {
              'id': 'holiday',
              'subject': 'Holiday',
              'isAllDay': true,
              'start': _time('2026-03-14T00:00:00'),
              'end': _time('2026-03-15T00:00:00'),
              'isOrganizer': true,
              'organizer': _person(_me),
            },
          ],
        },
        'GET $_v/calendars/$_sharedId/calendarView': (_) => {
          'value': [
            {
              'id': 'feed1',
              'subject': 'Open House',
              'start': _time('2026-03-13T23:30:00'),
              'end': _time('2026-03-14T01:30:00'),
              'isOrganizer': true,
              'organizer': _person(_me),
              'responseStatus': {'response': 'notResponded'},
            },
            {
              'id': 'boss1',
              'subject': 'Board',
              'start': _time('2026-03-13T09:00:00'),
              'end': _time('2026-03-13T10:00:00'),
              'isOrganizer': false,
              'organizer': _person('boss@contoso.com'),
              'responseStatus': {'response': 'none'},
              'attendees': [],
            },
          ],
        },
      });
      final events = await graph.provider().listEvents(
        DateTime.utc(2026, 3, 13),
        DateTime.utc(2026, 3, 16),
      );
      final view = graph.requests.firstWhere(
        (r) => r.url.path.endsWith('calendarView'),
      );
      expect(view.url.queryParameters['startDateTime'], '2026-03-13T00:00:00Z');
      expect(view.url.queryParameters['endDateTime'], '2026-03-16T00:00:00Z');
      expect(view.headers['prefer'], contains('outlook.timezone="UTC"'));

      expect(
        [for (final e in events) e.title],
        ['Focus', 'Planning', 'Holiday', 'Open House', 'Board'],
      );
      final [plain, invite, holiday, feed, board] = events;

      expect(feed.userIsOrganizer, isFalse);
      expect(feed.isPlain, isFalse);
      expect(feed.isInvitation, isFalse);

      expect(plain.providerId, '$_mainId/plain1');
      expect(plain.startUtc, DateTime.utc(2026, 3, 13));
      expect(plain.isPlain, isTrue);
      expect(plain.location, isNull);

      expect(invite.startUtc, start);
      expect(invite.isInvitation, isTrue);
      expect(invite.awaitingAnswer, isTrue);
      expect(invite.organizerEmail, 'maria@example.com');
      expect(invite.seriesId, '$_mainId/master1');
      expect(invite.location, 'Room 4');
      expect(invite.onlineMeetingUrl, 'https://teams.example.com/l/x');
      expect(
        invite.notes,
        'Numbers first.\n\nJoin: https://teams.example.com/l/x',
      );
      expect(invite.notesFormatted, isTrue);
      expect(plain.notes, isNull);
      expect(plain.notesFormatted, isFalse);
      expect(
        [for (final a in invite.attendees) (a.email, a.name, a.status)],
        [
          (_me, null, AttendeeStatus.needsAction),
          ('jon@example.org', 'Jon', AttendeeStatus.tentative),
        ],
      );

      expect(holiday.allDay, isTrue);
      expect(holiday.startUtc, DateTime.utc(2026, 3, 14));
      expect(holiday.endUtc, DateTime.utc(2026, 3, 15));

      expect(board.calendarId, _shared);
      expect(board.isInvitation, isFalse);
      expect(board.userIsOrganizer, isFalse);
    });

    test(
      'the user\'s answer comes from the event\'s response status',
      () async {
        Map<String, Object?> answered(String response) => {
          'id': 'e1',
          'subject': 'Sync',
          'start': _time('2026-03-13T15:00:00'),
          'end': _time('2026-03-13T16:00:00'),
          'isOrganizer': false,
          'organizer': _person('maria@example.com'),
          'responseStatus': {'response': response},
          'attendees': [_person(_me)],
        };
        for (final (response, expected) in [
          ('accepted', Response.accepted),
          ('tentativelyAccepted', Response.tentative),
          ('declined', Response.declined),
          ('notResponded', null),
        ]) {
          final graph = FakeGraph({
            'GET $_v/calendars/$_mainId': (_) => {'id': _main, 'canEdit': true},
            'GET $_v/events/e1': (_) => answered(response),
          });
          final event = await graph.provider().getEvent('$_mainId/e1');
          expect(event.userResponse, expected, reason: response);
          expect(event.calendarId, _main);
        }
      },
    );
  });

  group('Graph\'s limits', () {
    final calendars = {
      'value': [
        for (var i = 0; i < 6; i++) {'id': 'cal$i', 'name': 'Calendar $i'},
      ],
    };
    http.Response json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

    test(
      'no more than four requests to the mailbox are in flight at once',
      () async {
        var inFlight = 0, most = 0;
        final views = <String>[];
        final outlook = MicrosoftCalendarProvider(
          accountId: _me,
          accessToken: () async => 'token-1',
          httpClient: MockClient((request) async {
            most = max(most, ++inFlight);
            await Future<void>.delayed(const Duration(milliseconds: 5));
            inFlight--;
            if (request.url.path == '$_v/calendars') return json(calendars);
            views.add(request.url.pathSegments[3]);
            return json({'value': []});
          }),
        );
        await Future.wait([
          outlook.listEvents(start, end),
          outlook.listEvents(end, end.add(const Duration(days: 1))),
        ]);
        expect(views, hasLength(12));
        expect(most, 4);
      },
    );

    test('a request Graph turns away as too many is sent again once it has '
        'waited as long as Graph asked', () async {
      final waits = <Duration>[];
      var refused = false;
      final outlook = MicrosoftCalendarProvider(
        accountId: _me,
        accessToken: () async => 'token-1',
        httpClient: MockClient((request) async {
          if (!refused) {
            refused = true;
            return http.Response(
              '{"error":{"code":"ApplicationThrottled","message":"Application '
              'is over its MailboxConcurrency limit."}}',
              429,
              headers: {'retry-after': '2'},
            );
          }
          return json(calendars);
        }),
        wait: (d) async => waits.add(d),
      );
      expect(await outlook.listCalendars(), hasLength(6));
      expect(waits, [const Duration(seconds: 2)]);
    });

    test('a request turned away twice is a provider error', () async {
      final outlook = MicrosoftCalendarProvider(
        accountId: _me,
        accessToken: () async => 'token-1',
        httpClient: MockClient(
          (_) async => json({
            'error': {
              'message': 'Application is over its MailboxConcurrency limit.',
            },
          }, 429),
        ),
        wait: (_) async {},
      );
      await expectLater(
        outlook.listCalendars(),
        throwsA(
          isA<ProviderException>().having(
            (e) => e.statusCode,
            'statusCode',
            429,
          ),
        ),
      );
    });
  });

  group('writing', () {
    Map<String, Object?> created(http.Request r) => {
      ...jsonDecode(r.body) as Map<String, Object?>,
      'id': 'new1',
      'isOrganizer': true,
      'organizer': _person(_me),
      'start': _time('2026-03-13T15:00:00'),
      'end': _time('2026-03-13T16:00:00'),
      'attendees': [],
    };

    test('a plain event is created in UTC', () async {
      final graph = FakeGraph({'POST $_v/calendars/$_mainId/events': created});
      final event = await graph.provider().createEvent(
        NewEvent(
          calendarId: _main,
          content: EventContent(title: 'Focus', startUtc: start, endUtc: end),
        ),
      );
      expect(graph.bodyOf('POST'), {
        'subject': 'Focus',
        'start': {'dateTime': '2026-03-13T15:00:00', 'timeZone': 'UTC'},
        'end': {'dateTime': '2026-03-13T16:00:00', 'timeZone': 'UTC'},
        'attendees': [],
      });
      expect(event.providerId, '$_mainId/new1');
      expect(event.isPlain, isTrue);
    });

    test(
      'an invitation series carries attendees, the rule and the note',
      () async {
        final graph = FakeGraph({
          'POST $_v/calendars/$_mainId/events': created,
        });
        await graph.provider().createEvent(
          NewEvent(
            calendarId: _main,
            content: EventContent(
              title: 'Sync',
              startUtc: start,
              endUtc: end,
              attendeeEmails: ['maria@example.com'],
              location: 'Room 4',
              onlineMeetingUrl: 'https://meet.example.com/x',
              courtesyLine: courtesyLine(start),
            ),
            recurrence: UtcRecurrence(
              frequency: RecurrenceFrequency.weekly,
              interval: 2,
              weekdays: {DateTime.friday, DateTime.monday},
              count: 4,
            ),
          ),
        );
        final body = graph.bodyOf('POST');
        expect(body['attendees'], [
          {
            'emailAddress': {'address': 'maria@example.com'},
            'type': 'required',
          },
        ]);
        expect(body['location'], {'displayName': 'Room 4'});
        expect(body['body'], {
          'contentType': 'text',
          'content': '${courtesyLine(start)}\n\nhttps://meet.example.com/x',
        });
        expect(body['recurrence'], {
          'pattern': {
            'type': 'weekly',
            'interval': 2,
            'daysOfWeek': ['monday', 'friday'],
            'firstDayOfWeek': 'monday',
          },
          'range': {
            'type': 'numbered',
            'startDate': '2026-03-13',
            'numberOfOccurrences': 4,
            'recurrenceTimeZone': 'UTC',
          },
        });
      },
    );

    test('a series that ends on a date, or never', () async {
      final graph = FakeGraph({'POST $_v/calendars/$_mainId/events': created});
      Future<Object?> rangeOf(UtcRecurrence r) async {
        await graph.provider().createEvent(
          NewEvent(
            calendarId: _main,
            content: EventContent(title: 'Daily', startUtc: start, endUtc: end),
            recurrence: r,
          ),
        );
        return (graph.bodyOf('POST')['recurrence']! as Map)['range'];
      }

      // The last start at or before 14:59 on Mar 20 is Mar 19 at 15:00.
      expect(
        await rangeOf(
          UtcRecurrence(
            frequency: RecurrenceFrequency.daily,
            untilUtc: DateTime.utc(2026, 3, 20, 14, 59),
          ),
        ),
        {
          'type': 'endDate',
          'startDate': '2026-03-13',
          'endDate': '2026-03-19',
          'recurrenceTimeZone': 'UTC',
        },
      );
      expect(
        await rangeOf(UtcRecurrence(frequency: RecurrenceFrequency.daily)),
        {
          'type': 'noEnd',
          'startDate': '2026-03-13',
          'recurrenceTimeZone': 'UTC',
        },
      );
      expect(
        ((graph.bodyOf('POST')['recurrence']! as Map)['pattern']
            as Map)['type'],
        'daily',
      );
    });

    test('an edit writes UTC and keeps the attendees it names', () async {
      final existing = {
        'id': 'e1',
        'subject': 'Sync',
        'start': _time('2026-03-13T15:00:00'),
        'end': _time('2026-03-13T16:00:00'),
        'isOrganizer': true,
        'organizer': _person(_me),
        'attendees': [
          {
            ..._person('maria@example.com', 'Maria'),
            'type': 'optional',
            'status': {'response': 'accepted'},
          },
          {
            ..._person('jon@example.org'),
            'type': 'required',
            'status': {'response': 'declined'},
          },
        ],
      };
      final graph = FakeGraph({
        'GET $_v/events/e1': (_) => existing,
        'PATCH $_v/events/e1': (r) => {
          ...existing,
          ...jsonDecode(r.body) as Map<String, Object?>,
          'start': _time('2026-03-13T16:00:00'),
          'end': _time('2026-03-13T17:00:00'),
        },
      });
      final event = await graph.provider().updateEvent(
        '$_mainId/e1',
        EventContent(
          title: 'Sync, moved',
          startUtc: start.add(const Duration(hours: 1)),
          endUtc: end.add(const Duration(hours: 1)),
          attendeeEmails: ['Maria@example.com', 'lena@example.de'],
        ),
      );
      expect(graph.bodyOf('PATCH'), {
        'subject': 'Sync, moved',
        'start': {'dateTime': '2026-03-13T16:00:00', 'timeZone': 'UTC'},
        'end': {'dateTime': '2026-03-13T17:00:00', 'timeZone': 'UTC'},
        'location': {'displayName': ''},
        'attendees': [
          {
            'emailAddress': {'address': 'maria@example.com', 'name': 'Maria'},
            'type': 'optional',
          },
          {
            'emailAddress': {'address': 'lena@example.de'},
            'type': 'required',
          },
        ],
      });
      expect(event.startUtc, start.add(const Duration(hours: 1)));
    });

    group('an edit of the description', () {
      final existing = {
        'id': 'e1',
        'subject': 'Sync',
        'start': _time('2026-03-13T15:00:00'),
        'end': _time('2026-03-13T16:00:00'),
        'isOrganizer': true,
        'organizer': _person(_me),
        'attendees': [],
        'onlineMeeting': {'joinUrl': 'https://teams.example.com/l/x'},
        'body': {
          'contentType': 'html',
          'content':
              '<html><body><div>Agenda:<br>1. Numbers</div><div><br></div>'
              '<div><b>Bring</b> the draft.</div></body></html>',
        },
      };
      FakeGraph graph() => FakeGraph({
        'GET $_v/events/e1': (_) => existing,
        'PATCH $_v/events/e1': (r) => {
          ...existing,
          ...jsonDecode(r.body) as Map<String, Object?>,
        },
      });

      test('leaves the body alone when it reads the same, so its '
          'formatting stays', () async {
        final fake = graph();
        await fake.provider().updateEvent(
          '$_mainId/e1',
          EventContent(
            title: 'Sync, renamed',
            startUtc: start,
            endUtc: end,
            notes: 'Agenda:\n1. Numbers\n\nBring the draft.',
            onlineMeetingUrl: 'https://teams.example.com/l/x',
          ),
        );
        expect(fake.bodyOf('PATCH').containsKey('body'), isFalse);
      });

      test('writes the notes under a new courtesy line', () async {
        final fake = graph();
        await fake.provider().updateEvent(
          '$_mainId/e1',
          EventContent(
            title: 'Sync',
            startUtc: start,
            endUtc: end,
            attendeeEmails: ['maria@example.com'],
            courtesyLine: courtesyLine(start),
            notes: 'Agenda, changed',
          ),
        );
        expect(fake.bodyOf('PATCH')['body'], {
          'contentType': 'text',
          'content': '${courtesyLine(start)}\n\nAgenda, changed',
        });
      });
    });

    test('answering posts the reply and sends it', () async {
      final graph = FakeGraph({
        'POST $_v/events/e1/accept': (_) => null,
        'POST $_v/events/e1/tentativelyAccept': (_) => null,
        'POST $_v/events/e1/decline': (_) => null,
      });
      for (final response in Response.values) {
        await graph.provider().respond('$_mainId/e1', response);
      }
      expect(
        [for (final r in graph.requests) r.url.pathSegments.last],
        ['accept', 'tentativelyAccept', 'decline'],
      );
      for (final r in graph.requests) {
        expect(jsonDecode(r.body), {'sendResponse': true});
      }
    });

    test('cancelling an event or a series deletes it', () async {
      final graph = FakeGraph({
        'DELETE $_v/events/e1': (_) => null,
        'DELETE $_v/events/master1': (_) => null,
      });
      await graph.provider().cancelEvent('$_mainId/e1');
      await graph.provider().cancelEvent('$_mainId/master1');
      expect(
        [for (final r in graph.requests) r.url.path],
        ['$_v/events/e1', '$_v/events/master1'],
      );
    });

    test('cancelling one occurrence deletes that instance only', () async {
      final graph = FakeGraph({
        'GET $_v/events/master1/instances': (r) {
          expect(
            r.url.queryParameters['startDateTime'],
            '2026-03-13T15:00:00Z',
          );
          return {
            'value': [
              {
                'id': 'occ0',
                'start': _time('2026-03-13T14:00:00'),
                'end': _time('2026-03-13T15:00:00'),
              },
              {
                'id': 'occ1',
                'start': _time('2026-03-13T15:00:00'),
                'end': _time('2026-03-13T16:00:00'),
              },
            ],
          };
        },
        'DELETE $_v/events/occ1': (_) => null,
      });
      await graph.provider().cancelOccurrence('$_mainId/master1', start);
      expect(graph.requests.last.method, 'DELETE');
      expect(graph.requests.last.url.pathSegments.last, 'occ1');
    });

    test('a refusal carries Graph\'s message', () async {
      final graph = FakeGraph({});
      await expectLater(
        graph.provider().getEvent('$_mainId/missing'),
        throwsA(
          isA<ProviderException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.message, 'message', 'no route'),
        ),
      );
    });
  });

  group('invitations Exchange received', () {
    final calendarList = {
      'GET $_v/calendars': (_) => {
        'value': [
          {'id': _main, 'name': 'Calendar', 'canEdit': true},
          {'id': _shared, 'name': 'Team', 'canEdit': false},
        ],
      },
    };
    Map<String, Object?> meeting(
      String id,
      String start, {
      bool cancelled = false,
      String? master,
    }) => {
      'id': id,
      'subject': cancelled ? 'Canceled: Weekly' : 'Weekly',
      'isCancelled': cancelled,
      'start': _time(start),
      'end': _time(start.replaceFirst('T16:00', 'T16:30')),
      'isOrganizer': false,
      'organizer': _person('troop@gmail.example'),
      'responseStatus': {'response': 'accepted'},
      'attendees': [
        {
          ..._person(_me),
          'type': 'required',
          'status': {'response': 'accepted'},
        },
      ],
      'type': master == null ? 'seriesMaster' : 'occurrence',
      'seriesMasterId': ?master,
    };

    test('a cancelled invitation stays, marked cancelled', () async {
      final graph = FakeGraph({
        ...calendarList,
        'GET $_v/calendars/$_mainId/calendarView': (_) => {
          'value': [
            meeting('o2', '2026-12-18T16:00:00', cancelled: true, master: 'w1'),
            {
              'id': 'gone',
              'isCancelled': true,
              'subject': 'Gone',
              'isOrganizer': true,
              'organizer': _person(_me),
              'start': _time('2026-12-18T17:00:00'),
              'end': _time('2026-12-18T18:00:00'),
            },
          ],
        },
        'GET $_v/calendars/$_sharedId/calendarView': (_) => {'value': []},
      });
      final events = await graph.provider().listEvents(
        DateTime.utc(2026, 12, 14),
        DateTime.utc(2026, 12, 21),
      );
      final called = events.single;
      expect(called.cancelled, isTrue);
      expect(called.canRespond, isFalse);
      expect(called.isInvitation, isTrue);
    });

    test('found by its UID, and by the occurrence a message names', () async {
      final graph = FakeGraph({
        ...calendarList,
        'GET $_v/calendars/$_mainId/events': (r) => {
          'value': [
            if (r.url.queryParameters[r'$filter'] ==
                "iCalUId eq '040000008200E00074C5'")
              meeting('w1', '2026-12-11T16:00:00'),
          ],
        },
        'GET $_v/calendars/$_sharedId/events': (_) => {'value': []},
        'GET $_v/events/w1/instances': (r) => {
          'value': [
            if (r.url.queryParameters['startDateTime'] ==
                '2026-12-18T16:00:00Z')
              meeting(
                'o2',
                '2026-12-18T16:00:00',
                cancelled: true,
                master: 'w1',
              ),
          ],
        },
      });
      final microsoft = graph.provider();
      final series = await microsoft.findInvitation('040000008200E00074C5');
      expect(series?.providerId, '$_mainId/w1');
      expect(series?.isInvitation, isTrue);
      final one = await microsoft.findInvitation(
        '040000008200E00074C5',
        occurrence: DateTime.utc(2026, 12, 18, 16),
      );
      expect(one?.providerId, '$_mainId/o2');
      expect(one?.seriesId, '$_mainId/w1');
      expect(one?.cancelled, isTrue);
      expect(await microsoft.findInvitation('unknown'), isNull);
    });
  });
}
