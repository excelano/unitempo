// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

const _me = 'me@example.com';
final _cal = Uri.encodeComponent(_me);
final _base = '/calendar/v3/calendars/$_cal/events';

/// A fake Google that records requests and answers from [routes], keyed by
/// `METHOD path`.
class FakeGoogle {
  FakeGoogle(this.routes);

  final Map<String, Object? Function(http.Request)> routes;
  final requests = <http.Request>[];

  late final client = MockClient((request) async {
    requests.add(request);
    final route = routes['${request.method} ${request.url.path}'];
    if (route == null) {
      return http.Response('{"error":{"message":"no route"}}', 404);
    }
    final body = route(request);
    return body == null
        ? http.Response('', 204)
        : http.Response(
            jsonEncode(body),
            200,
            headers: {'content-type': 'application/json'},
          );
  });

  GoogleCalendarProvider provider() => GoogleCalendarProvider(
    accountId: _me,
    accessToken: () async => 'token-1',
    httpClient: client,
  );

  Map<String, Object?> bodyOf(String method) =>
      jsonDecode(requests.lastWhere((r) => r.method == method).body)
          as Map<String, Object?>;
}

Map<String, Object?> _created(http.Request r, String id) => {
  ...jsonDecode(r.body) as Map<String, Object?>,
  'id': id,
  'organizer': {'email': _me, 'self': true},
};

void main() {
  final start = DateTime.utc(2026, 3, 13, 15);
  final end = DateTime.utc(2026, 3, 13, 16);

  test('a plain event is created in UTC and notifies no one', () async {
    final google = FakeGoogle({'POST $_base': (r) => _created(r, 'new1')});
    final event = await google.provider().createEvent(
      NewEvent(
        calendarId: _me,
        content: EventContent(title: 'Focus', startUtc: start, endUtc: end),
      ),
    );
    final request = google.requests.single;
    expect(request.url.queryParameters['sendUpdates'], 'all');
    expect(google.bodyOf('POST'), {
      'summary': 'Focus',
      'start': {'dateTime': '2026-03-13T15:00:00Z', 'timeZone': 'UTC'},
      'end': {'dateTime': '2026-03-13T16:00:00Z', 'timeZone': 'UTC'},
      'attendees': [],
    });
    expect(event.providerId, '$_cal/new1');
    expect(event.startUtc, start);
    expect(event.isPlain, isTrue);
  });

  test(
    'an invitation series carries attendees, the rule and the note',
    () async {
      final google = FakeGoogle({'POST $_base': (r) => _created(r, 'series1')});
      await google.provider().createEvent(
        NewEvent(
          calendarId: _me,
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
            weekdays: {DateTime.friday},
            count: 4,
          ),
        ),
      );
      final body = google.bodyOf('POST');
      expect(body['attendees'], [
        {'email': 'maria@example.com'},
      ]);
      expect(body['recurrence'], [
        'RRULE:FREQ=WEEKLY;INTERVAL=1;BYDAY=FR;COUNT=4',
      ]);
      expect(body['location'], 'Room 4');
      expect(
        body['description'],
        '${courtesyLine(start)}\n\nhttps://meet.example.com/x',
      );
      expect((body['start']! as Map)['timeZone'], 'UTC');
    },
  );

  final existing = {
    'id': 'e1',
    'summary': 'Sync',
    'start': {
      'dateTime': '2026-03-13T10:00:00-05:00',
      'timeZone': 'America/Chicago',
    },
    'end': {
      'dateTime': '2026-03-13T11:00:00-05:00',
      'timeZone': 'America/Chicago',
    },
    'organizer': {'email': _me, 'self': true},
    'attendees': [
      {
        'email': _me,
        'self': true,
        'organizer': true,
        'responseStatus': 'accepted',
      },
      {'email': 'maria@example.com', 'responseStatus': 'accepted'},
      {'email': 'jon@example.org', 'responseStatus': 'declined'},
    ],
  };

  test('an edit writes UTC, keeps answers, and sends updates', () async {
    final google = FakeGoogle({
      'GET $_base/e1': (_) => existing,
      'PATCH $_base/e1': (r) => {
        ...existing,
        ...jsonDecode(r.body) as Map<String, Object?>,
      },
    });
    await google.provider().updateEvent(
      '$_cal/e1',
      EventContent(
        title: 'Sync, moved',
        startUtc: start.add(const Duration(hours: 1)),
        endUtc: end.add(const Duration(hours: 1)),
        attendeeEmails: ['maria@example.com', 'lena@example.de'],
      ),
    );
    final patch = google.requests.lastWhere((r) => r.method == 'PATCH');
    expect(patch.url.queryParameters['sendUpdates'], 'all');
    final body = google.bodyOf('PATCH');
    expect(body['start'], {
      'dateTime': '2026-03-13T16:00:00Z',
      'timeZone': 'UTC',
    });
    expect(body['attendees'], [
      {
        'email': _me,
        'self': true,
        'organizer': true,
        'responseStatus': 'accepted',
      },
      {'email': 'maria@example.com', 'responseStatus': 'accepted'},
      {'email': 'lena@example.de'},
    ]);
    expect(body['location'], null);
    expect(body['description'], null);
  });

  group('an edit of the description', () {
    Future<Map<String, Object?>> patch(
      Map<String, Object?> stored,
      EventContent content,
    ) async {
      final google = FakeGoogle({
        'GET $_base/e1': (_) => {...existing, ...stored},
        'PATCH $_base/e1': (r) => {
          ...existing,
          ...jsonDecode(r.body) as Map<String, Object?>,
        },
      });
      await google.provider().updateEvent('$_cal/e1', content);
      return google.bodyOf('PATCH');
    }

    EventContent content({String? courtesy, String? notes, String? link}) =>
        EventContent(
          title: 'Sync',
          startUtc: start,
          endUtc: end,
          attendeeEmails: ['maria@example.com'],
          courtesyLine: courtesy,
          notes: notes,
          onlineMeetingUrl: link,
        );

    test('writes the notes under the courtesy line', () async {
      final body = await patch({
        'description': 'Agenda',
      }, content(courtesy: courtesyLine(start), notes: 'Agenda, changed'));
      expect(body['description'], '${courtesyLine(start)}\n\nAgenda, changed');
    });

    test('leaves a description that reads the same alone, so its '
        'formatting stays', () async {
      final body = await patch(
        {
          'description': 'Agenda:<br><b>Numbers</b>',
          'hangoutLink': 'https://meet.google.com/abc',
        },
        content(notes: 'Agenda:\nNumbers', link: 'https://meet.google.com/abc'),
      );
      expect(body.containsKey('description'), isFalse);
    });

    test('clears notes taken away', () async {
      final body = await patch({'description': 'Agenda'}, content());
      expect(body.containsKey('description'), isTrue);
      expect(body['description'], isNull);
    });
  });

  test('answering sets only the user\'s own status', () async {
    final invitation = {
      ...existing,
      'organizer': {'email': 'maria@example.com'},
      'attendees': [
        {
          'email': 'maria@example.com',
          'organizer': true,
          'responseStatus': 'accepted',
        },
        {'email': _me, 'self': true, 'responseStatus': 'needsAction'},
      ],
    };
    final google = FakeGoogle({
      'GET $_base/e1': (_) => invitation,
      'PATCH $_base/e1': (r) => invitation,
    });
    await google.provider().respond('$_cal/e1', Response.tentative);
    final patch = google.requests.lastWhere((r) => r.method == 'PATCH');
    expect(patch.url.queryParameters['sendUpdates'], 'all');
    expect(google.bodyOf('PATCH'), {
      'attendees': [
        {
          'email': 'maria@example.com',
          'organizer': true,
          'responseStatus': 'accepted',
        },
        {'email': _me, 'self': true, 'responseStatus': 'tentative'},
      ],
    });
  });

  test('cancelling an event or a series deletes it and notifies', () async {
    final google = FakeGoogle({
      'DELETE $_base/e1': (_) => null,
      'DELETE $_base/series1': (_) => null,
    });
    await google.provider().cancelEvent('$_cal/e1');
    await google.provider().cancelEvent('$_cal/series1');
    expect(
      [
        for (final r in google.requests)
          (
            r.method,
            r.url.pathSegments.last,
            r.url.queryParameters['sendUpdates'],
          ),
      ],
      [('DELETE', 'e1', 'all'), ('DELETE', 'series1', 'all')],
    );
  });

  test('moving an event or a series keeps it and notifies no one', () async {
    const team = 'team@group.calendar.google.com';
    Map<String, Object?> moved(http.Request r) => {
      'id': r.url.pathSegments[r.url.pathSegments.length - 2],
      'summary': 'Plan',
      'start': {'dateTime': '2026-03-13T15:00:00Z'},
      'end': {'dateTime': '2026-03-13T16:00:00Z'},
      'organizer': {'email': _me, 'self': true},
    };
    final google = FakeGoogle({
      'POST $_base/e1/move': moved,
      'POST $_base/series1/move': moved,
    });
    final google1 = google.provider();
    await google1.moveEvent('$_cal/e1', team);
    await google1.moveEvent('$_cal/series1', team);
    expect(
      [
        for (final r in google.requests)
          (
            r.url.pathSegments[r.url.pathSegments.length - 2],
            r.url.queryParameters['destination'],
            r.url.queryParameters['sendUpdates'],
          ),
      ],
      [('e1', team, null), ('series1', team, null)],
    );
  });

  test('cancelling one occurrence deletes that instance only', () async {
    final google = FakeGoogle({
      'GET $_base/series1/instances': (r) {
        expect(r.url.queryParameters['timeMin'], '2026-03-13T15:00:00Z');
        return {
          'items': [
            {
              'id': 'series1_20260313T150000Z',
              'recurringEventId': 'series1',
              'start': {'dateTime': '2026-03-13T15:00:00Z'},
              'end': {'dateTime': '2026-03-13T16:00:00Z'},
            },
          ],
        };
      },
      'DELETE $_base/series1_20260313T150000Z': (_) => null,
    });
    await google.provider().cancelOccurrence('$_cal/series1', start);
    final delete = google.requests.last;
    expect(delete.method, 'DELETE');
    expect(delete.url.pathSegments.last, 'series1_20260313T150000Z');
    expect(delete.url.queryParameters['sendUpdates'], 'all');
  });
}
