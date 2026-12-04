// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'google_write_test.dart' show FakeGoogle;

const _me = 'me@example.com';
final _cal = Uri.encodeComponent(_me);
final _base = '/calendar/v3/calendars/$_cal/events';

Map<String, Object?> _master({String timeZone = 'UTC'}) => {
  'id': 'weekly',
  'summary': 'Planning',
  'organizer': {'email': _me, 'self': true},
  'start': {
    'dateTime': timeZone == 'UTC'
        ? '2026-03-02T15:00:00Z'
        : '2026-03-02T09:00:00-06:00',
    'timeZone': timeZone,
  },
  'end': {
    'dateTime': timeZone == 'UTC'
        ? '2026-03-02T16:00:00Z'
        : '2026-03-02T10:00:00-06:00',
    'timeZone': timeZone,
  },
  'recurrence': ['RRULE:FREQ=WEEKLY;BYDAY=MO'],
  'description': 'Bring the numbers.',
  'attendees': [
    {'email': 'ann@example.com', 'responseStatus': 'accepted'},
  ],
};

void main() {
  final at = DateTime.utc(2026, 3, 9, 15);

  FakeGoogle withSeries({String timeZone = 'UTC'}) => FakeGoogle({
    'GET $_base/weekly': (_) => _master(timeZone: timeZone),
    'GET $_base/weekly/instances': (r) {
      expect(r.url.queryParameters['showDeleted'], 'true');
      return {
        'items': [
          {
            'id': 'weekly_20260309T150000Z',
            'status': 'cancelled',
            'originalStartTime': {'dateTime': '2026-03-09T15:00:00Z'},
          },
          {
            'id': 'weekly_20260316T150000Z',
            'status': 'confirmed',
            'summary': 'Planning',
            'originalStartTime': {'dateTime': '2026-03-16T15:00:00Z'},
            'start': {'dateTime': '2026-03-16T17:00:00Z'},
            'end': {'dateTime': '2026-03-16T18:00:00Z'},
          },
          {
            'id': 'weekly_20260323T150000Z',
            'status': 'confirmed',
            'summary': 'Planning',
            'originalStartTime': {'dateTime': '2026-03-23T15:00:00Z'},
            'start': {'dateTime': '2026-03-23T15:00:00Z'},
            'end': {'dateTime': '2026-03-23T16:00:00Z'},
          },
        ],
      };
    },
    'PATCH $_base/weekly': (r) => {
      ..._master(timeZone: timeZone),
      ...jsonDecode(r.body) as Map<String, Object?>,
    },
  });

  test('a UTC series reads with its rule, cancelled and changed '
      'occurrences', () async {
    final rule = await withSeries().provider().seriesRule(
      '$_cal/weekly',
      atUtc: at,
    );
    expect(rule.startUtc, DateTime.utc(2026, 3, 2, 15));
    expect(rule.endUtc, DateTime.utc(2026, 3, 2, 16));
    expect(rule.zone, isNull);
    expect(rule.recurrence!.weekdays, {DateTime.monday});
    expect(rule.cancelled, {DateTime.utc(2026, 3, 9, 15)});
    expect(rule.changed, {DateTime.utc(2026, 3, 16, 15)});
  });

  test('a series in a zone reads with its zone', () async {
    final rule = await withSeries(
      timeZone: 'America/Chicago',
    ).provider().seriesRule('$_cal/weekly', atUtc: at);
    expect(rule.zone, 'America/Chicago');
    expect(rule.startUtc, DateTime.utc(2026, 3, 2, 15));
    expect(rule.recurrence!.weekdays, {DateTime.monday});
  });

  final content = EventContent(
    title: 'Planning, renamed',
    startUtc: DateTime.utc(2026, 3, 2, 16),
    endUtc: DateTime.utc(2026, 3, 2, 17),
    attendeeEmails: const ['ann@example.com', 'bo@example.com'],
    notes: 'Bring the numbers.',
  );

  test('a content edit writes no time, rule or zone, and notifies', () async {
    final google = withSeries(timeZone: 'America/Chicago');
    await google.provider().updateSeries(
      '$_cal/weekly',
      SeriesEdit.content(content),
    );
    final patch = google.requests.lastWhere((r) => r.method == 'PATCH');
    expect(patch.url.queryParameters['sendUpdates'], 'all');
    final body = google.bodyOf('PATCH');
    expect(body.keys, isNot(contains('start')));
    expect(body.keys, isNot(contains('end')));
    expect(body.keys, isNot(contains('recurrence')));
    expect(body['summary'], 'Planning, renamed');
    expect(body.keys, isNot(contains('description')));
    expect(
      [for (final a in body['attendees']! as List) (a as Map)['email']],
      ['ann@example.com', 'bo@example.com'],
    );
  });

  test('a retimed edit writes UTC times and the rule', () async {
    final google = withSeries(timeZone: 'America/Chicago');
    final recurrence = UtcRecurrence(
      frequency: RecurrenceFrequency.weekly,
      weekdays: {DateTime.monday, DateTime.thursday},
    );
    await google.provider().updateSeries(
      '$_cal/weekly',
      SeriesEdit.retimed(content, recurrence: recurrence),
    );
    final body = google.bodyOf('PATCH');
    expect(body['start'], {
      'dateTime': '2026-03-02T16:00:00Z',
      'timeZone': 'UTC',
    });
    expect(body['end'], {
      'dateTime': '2026-03-02T17:00:00Z',
      'timeZone': 'UTC',
    });
    expect(body['recurrence'], [recurrence.toRrule()]);
  });

  test('a retimed edit without a rule keeps the rule', () async {
    final google = withSeries();
    await google.provider().updateSeries(
      '$_cal/weekly',
      SeriesEdit.retimed(content),
    );
    final body = google.bodyOf('PATCH');
    expect(body.keys, contains('start'));
    expect(body.keys, isNot(contains('recurrence')));
  });

  test('editing one occurrence changes that instance', () async {
    final google = FakeGoogle({
      'GET $_base/weekly_20260323T150000Z': (_) => {
        'id': 'weekly_20260323T150000Z',
        'recurringEventId': 'weekly',
        'summary': 'Planning',
        'organizer': {'email': _me, 'self': true},
        'start': {'dateTime': '2026-03-23T15:00:00Z'},
        'end': {'dateTime': '2026-03-23T16:00:00Z'},
      },
      'PATCH $_base/weekly_20260323T150000Z': (r) => {
        'id': 'weekly_20260323T150000Z',
        'recurringEventId': 'weekly',
        ...jsonDecode(r.body) as Map<String, Object?>,
      },
    });
    final event = await google.provider().updateEvent(
      '$_cal/weekly_20260323T150000Z',
      content,
    );
    expect(event.seriesId, '$_cal/weekly');
    expect(google.bodyOf('PATCH')['start'], {
      'dateTime': '2026-03-02T16:00:00Z',
      'timeZone': 'UTC',
    });
  });
}
