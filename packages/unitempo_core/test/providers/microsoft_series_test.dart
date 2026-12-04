// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'microsoft_test.dart' show FakeGraph;

const _main = 'AAMkCal=';
final _mainId = Uri.encodeComponent(_main);
const _v = '/v1.0/me';

Map<String, Object?> _time(DateTime utc) => {
  'dateTime':
      '${utc.toIso8601String().split('.').first.replaceAll('Z', '')}.0000000',
  'timeZone': 'UTC',
};

void main() {
  final at = DateTime.utc(2026, 12, 7, 15);
  DateTime chicago(int y, int m, int d) =>
      utcFromWallClock(DateTime.utc(y, m, d, 9), 'America/Chicago');

  Map<String, Object?> master({
    String type = 'weekly',
    String zone = 'Central Standard Time',
  }) => {
    'id': 'master1',
    'subject': 'Planning',
    'isOrganizer': true,
    'type': 'seriesMaster',
    'start': _time(chicago(2026, 3, 2)),
    'end': _time(chicago(2026, 3, 2).add(const Duration(hours: 1))),
    'recurrence': {
      'pattern': {
        'type': type,
        'interval': 1,
        'daysOfWeek': ['monday'],
        'firstDayOfWeek': 'sunday',
      },
      'range': {
        'type': 'endDate',
        'startDate': '2026-03-02',
        'endDate': '2027-03-01',
        'recurrenceTimeZone': zone,
      },
    },
    'attendees': [
      {
        'emailAddress': {'address': 'ann@example.com'},
        'type': 'required',
      },
    ],
    'body': {'contentType': 'text', 'content': 'Bring the numbers.'},
  };

  FakeGraph withSeries({
    String type = 'weekly',
    String zone = 'Central Standard Time',
  }) => FakeGraph({
    'GET $_v/events/master1': (_) => master(type: type, zone: zone),
    'GET $_v/events/master1/instances': (_) {
      final instances = <Map<String, Object?>>[];
      for (
        var day = DateTime.utc(2026, 3, 2);
        !day.isAfter(DateTime.utc(2027, 3, 1));
        day = day.add(const Duration(days: 7))
      ) {
        final original = chicago(day.year, day.month, day.day);
        if (original == chicago(2026, 3, 16)) continue;
        final moved = original == chicago(2026, 3, 23);
        instances.add({
          'id': 'occ$day',
          'type': moved ? 'exception' : 'occurrence',
          'originalStart': original.toIso8601String(),
          'start': _time(
            moved ? original.add(const Duration(hours: 2)) : original,
          ),
          'end': _time(original.add(const Duration(hours: 1))),
        });
      }
      return {'value': instances};
    },
    'PATCH $_v/events/master1': (r) => {
      ...master(type: type, zone: zone),
      ...jsonDecode(r.body) as Map<String, Object?>,
    },
  });

  test('a series in a Windows zone reads in that zone, with its cancelled '
      'and changed occurrences', () async {
    final rule = await withSeries().provider().seriesRule(
      '$_mainId/master1',
      atUtc: at,
    );
    expect(rule.zone, 'America/Chicago');
    expect(rule.startUtc, chicago(2026, 3, 2));
    expect(rule.recurrence!.weekdays, {DateTime.monday});
    expect(rule.recurrence!.untilUtc, DateTime.utc(2027, 3, 2, 5, 59, 59));
    expect(rule.cancelled, {chicago(2026, 3, 16)});
    expect(rule.changed, {chicago(2026, 3, 23)});
  });

  test('a series in UTC reads without a zone', () async {
    final rule = await withSeries(
      zone: 'UTC',
    ).provider().seriesRule('$_mainId/master1', atUtc: at);
    expect(rule.zone, isNull);
    expect(rule.recurrence, isNotNull);
  });

  test('a fortnightly series on Sunday and Wednesday in Sunday weeks has no '
      'rule Unitempo can write', () async {
    final fortnightly = master(zone: 'UTC');
    final recurrence = fortnightly['recurrence']! as Map<String, Object?>;
    recurrence['pattern'] = {
      'type': 'weekly',
      'interval': 2,
      'daysOfWeek': ['sunday', 'wednesday'],
      'firstDayOfWeek': 'sunday',
    };
    final rule = await FakeGraph({
      'GET $_v/events/master1': (_) => fortnightly,
    }).provider().seriesRule('$_mainId/master1', atUtc: at);
    expect(rule.recurrence, isNull);
  });

  test('a monthly series has no rule Unitempo can write', () async {
    final rule = await withSeries(
      type: 'relativeMonthly',
    ).provider().seriesRule('$_mainId/master1', atUtc: at);
    expect(rule.recurrence, isNull);
    expect(rule.zone, 'America/Chicago');
  });

  test('a zone Unitempo does not know leaves the rule unwritable and the '
      'series zoned', () async {
    final rule = await withSeries(
      zone: 'Nowhere Standard Time',
    ).provider().seriesRule('$_mainId/master1', atUtc: at);
    expect(rule.recurrence, isNull);
    expect(rule.zoned, isTrue);
  });

  final content = EventContent(
    title: 'Planning, renamed',
    startUtc: DateTime.utc(2026, 3, 2, 16),
    endUtc: DateTime.utc(2026, 3, 2, 17),
    attendeeEmails: const ['ann@example.com'],
    notes: 'Bring the numbers.',
  );

  test('a content edit writes no time or rule', () async {
    final graph = withSeries();
    await graph.provider().updateSeries(
      '$_mainId/master1',
      SeriesEdit.content(content),
    );
    final body = graph.bodyOf('PATCH');
    expect(body['subject'], 'Planning, renamed');
    expect(body.keys, isNot(contains('start')));
    expect(body.keys, isNot(contains('end')));
    expect(body.keys, isNot(contains('recurrence')));
    expect(body.keys, isNot(contains('body')));
  });

  test('a retimed edit writes UTC times and a UTC rule', () async {
    final graph = withSeries();
    final recurrence = UtcRecurrence(
      frequency: RecurrenceFrequency.weekly,
      weekdays: {DateTime.monday},
    );
    await graph.provider().updateSeries(
      '$_mainId/master1',
      SeriesEdit.retimed(content, recurrence: recurrence),
    );
    final body = graph.bodyOf('PATCH');
    expect(body['start'], {
      'dateTime': '2026-03-02T16:00:00',
      'timeZone': 'UTC',
    });
    final range =
        (body['recurrence']! as Map<String, Object?>)['range']!
            as Map<String, Object?>;
    expect(range['recurrenceTimeZone'], 'UTC');
    expect(range['startDate'], '2026-03-02');
  });

  test('editing one occurrence patches that occurrence', () async {
    final graph = FakeGraph({
      'GET $_v/events/occ1': (_) => {
        'id': 'occ1',
        'seriesMasterId': 'master1',
        'subject': 'Planning',
        'isOrganizer': true,
        'start': _time(DateTime.utc(2026, 3, 23, 14)),
        'end': _time(DateTime.utc(2026, 3, 23, 15)),
      },
      'PATCH $_v/events/occ1': (r) => {
        'id': 'occ1',
        'seriesMasterId': 'master1',
        'isOrganizer': true,
        ...jsonDecode(r.body) as Map<String, Object?>,
      },
    });
    final event = await graph.provider().updateEvent('$_mainId/occ1', content);
    expect(event.seriesId, '$_mainId/master1');
    expect(graph.bodyOf('PATCH')['start'], {
      'dateTime': '2026-03-02T16:00:00',
      'timeZone': 'UTC',
    });
  });
}
