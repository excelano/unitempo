// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// A feed of holidays and a weekly class in Berlin, with one week skipped
/// and one moved, as calendar apps publish them.
String _feed({String ttl = 'PT6H'}) => [
  'BEGIN:VCALENDAR',
  'VERSION:2.0',
  'PRODID:-//Example//Feeds//EN',
  'X-WR-CALNAME:School',
  'REFRESH-INTERVAL;VALUE=DURATION:$ttl',
  'BEGIN:VTIMEZONE',
  'TZID:Europe/Berlin',
  'BEGIN:STANDARD',
  'DTSTART:19701025T030000',
  'TZOFFSETFROM:+0200',
  'TZOFFSETTO:+0100',
  'RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU',
  'END:STANDARD',
  'BEGIN:DAYLIGHT',
  'DTSTART:19700329T020000',
  'TZOFFSETFROM:+0100',
  'TZOFFSETTO:+0200',
  'RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU',
  'END:DAYLIGHT',
  'END:VTIMEZONE',
  'BEGIN:VEVENT',
  'UID:christmas@example.org',
  'DTSTART;VALUE=DATE:20261225',
  'DTEND;VALUE=DATE:20261226',
  'SUMMARY:Christmas Day',
  'END:VEVENT',
  'BEGIN:VEVENT',
  'UID:class@example.org',
  'DTSTART;TZID=Europe/Berlin:20261012T090000',
  'DTEND;TZID=Europe/Berlin:20261012T100000',
  'RRULE:FREQ=WEEKLY;COUNT=4',
  'EXDATE;TZID=Europe/Berlin:20261019T090000',
  'SUMMARY:Class',
  'LOCATION:Room 4',
  r'DESCRIPTION:Bring a pencil.\n\nhttps://class.example.org/live',
  'ORGANIZER:mailto:school@example.org',
  'END:VEVENT',
  'BEGIN:VEVENT',
  'UID:class@example.org',
  'RECURRENCE-ID;TZID=Europe/Berlin:20261026T090000',
  'DTSTART;TZID=Europe/Berlin:20261026T110000',
  'DTEND;TZID=Europe/Berlin:20261026T120000',
  'SUMMARY:Class, moved',
  'END:VEVENT',
  'BEGIN:VEVENT',
  'UID:called-off@example.org',
  'DTSTART:20261014T120000Z',
  'DTEND:20261014T130000Z',
  'STATUS:CANCELLED',
  'SUMMARY:Called off',
  'END:VEVENT',
  'END:VCALENDAR',
  '',
].join('\r\n');

/// Serves [feed] at https://feeds.example.org/school.ics with an ETag, and
/// answers a request that carries it with 304.
class FeedServer {
  FeedServer(this.feed);

  String feed;
  var etag = '"v1"';
  final requests = <http.BaseRequest>[];

  late final client = MockClient((r) async {
    requests.add(r);
    if (r.url.toString() != 'https://feeds.example.org/school.ics') {
      return http.Response('not found', 404);
    }
    if (r.headers['if-none-match'] == etag) return http.Response('', 304);
    return http.Response(
      feed,
      200,
      headers: {'etag': etag, 'content-type': 'text/calendar; charset=utf-8'},
    );
  });
}

void main() {
  var now = DateTime.utc(2026, 10, 1, 12);
  late FeedServer server;
  SubscribedCalendarProvider subscribe([
    String url = 'webcal://feeds.example.org/school.ics',
  ]) => SubscribedCalendarProvider(
    url: url,
    httpClient: server.client,
    now: () => now,
  );

  setUp(() {
    now = DateTime.utc(2026, 10, 1, 12);
    server = FeedServer(_feed());
  });

  test('a webcal address is fetched over https, and its calendar is named '
      'by the feed and read-only', () async {
    final feed = subscribe();
    await feed.verify();
    final calendar = (await feed.listCalendars()).single;
    expect(calendar.name, 'School');
    expect(calendar.writable, isFalse);
    expect(calendar.canInvite, isFalse);
    expect(calendar.color, isNull);
    expect(feed.accountId, 'https://feeds.example.org/school.ics');
    expect(server.requests.single.url.scheme, 'https');
  });

  test('a feed gives its colour as Apple or RFC 7986 writes it', () async {
    server.feed = _feed().replaceFirst(
      'X-WR-CALNAME:School\r\n',
      'X-WR-CALNAME:School\r\nX-APPLE-CALENDAR-COLOR:#0B8043\r\n',
    );
    expect((await subscribe().listCalendars()).single.color, 0xFF0B8043);
    server.feed = _feed().replaceFirst(
      'X-WR-CALNAME:School\r\n',
      'X-WR-CALNAME:School\r\nCOLOR:turquoise\r\n',
    );
    expect((await subscribe().listCalendars()).single.color, 0xFF40E0D0);
  });

  test('a feed without a name is named by its host', () async {
    server.feed = _feed().replaceFirst('X-WR-CALNAME:School\r\n', '');
    expect(
      (await subscribe().listCalendars()).single.name,
      'feeds.example.org',
    );
  });

  test('holidays are whole UTC days, series are expanded in their zone, '
      'and cancelled events are left out', () async {
    final events = await subscribe().listEvents(
      DateTime.utc(2026, 10, 1),
      DateTime.utc(2027, 1, 1),
    );
    expect(
      [for (final e in events) (e.title, e.startUtc, e.allDay)],
      [
        ('Class', DateTime.utc(2026, 10, 12, 7), false),
        ('Class, moved', DateTime.utc(2026, 10, 26, 10), false),
        ('Class', DateTime.utc(2026, 11, 2, 8), false),
        ('Christmas Day', DateTime.utc(2026, 12, 25), true),
      ],
    );
    final first = events.first;
    expect(first.userIsOrganizer, isFalse);
    expect(first.isInvitation, isFalse);
    expect(first.organizerEmail, 'school@example.org');
    expect(first.location, 'Room 4');
    expect(first.notes, 'Bring a pencil.');
    expect(first.onlineMeetingUrl, 'https://class.example.org/live');
    expect(first.seriesId, isNotNull);
    expect(first.recurrenceId, DateTime.utc(2026, 10, 12, 7));
  });

  test('an event is found again by its id', () async {
    final feed = subscribe();
    final events = await feed.listEvents(
      DateTime.utc(2026, 10, 1),
      DateTime.utc(2027, 1, 1),
    );
    for (final e in events) {
      final again = await feed.getEvent(e.providerId);
      expect((again.title, again.startUtc), (e.title, e.startUtc));
    }
  });

  test('the feed is fetched again once its refresh interval has passed, '
      'and an unchanged feed is not sent again', () async {
    final feed = subscribe();
    final range = (DateTime.utc(2026, 10, 1), DateTime.utc(2027, 1, 1));
    await feed.listEvents(range.$1, range.$2);
    now = now.add(const Duration(hours: 5));
    await feed.listEvents(range.$1, range.$2);
    expect(server.requests, hasLength(1));
    now = now.add(const Duration(hours: 2));
    final events = await feed.listEvents(range.$1, range.$2);
    expect(server.requests, hasLength(2));
    expect(server.requests.last.headers['if-none-match'], '"v1"');
    expect(events, hasLength(4));
    server
      ..feed = _feed().replaceAll('Christmas Day', 'Christmas')
      ..etag = '"v2"';
    now = now.add(const Duration(hours: 7));
    final changed = await feed.listEvents(range.$1, range.$2);
    expect(changed.last.title, 'Christmas');
  });

  test('a feed is fetched at most every 15 minutes, and every hour when it '
      'names no interval', () async {
    final range = (DateTime.utc(2026, 10, 1), DateTime.utc(2027, 1, 1));
    server.feed = _feed(ttl: 'PT1M');
    final often = subscribe();
    await often.listEvents(range.$1, range.$2);
    now = now.add(const Duration(minutes: 10));
    await often.listEvents(range.$1, range.$2);
    expect(server.requests, hasLength(1));
    server.feed = _feed().replaceFirst(
      RegExp(r'REFRESH-INTERVAL[^\r]*\r\n'),
      '',
    );
    final quiet = subscribe();
    await quiet.listEvents(range.$1, range.$2);
    now = now.add(const Duration(minutes: 50));
    await quiet.listEvents(range.$1, range.$2);
    expect(server.requests, hasLength(2));
    now = now.add(const Duration(minutes: 20));
    await quiet.listEvents(range.$1, range.$2);
    expect(server.requests, hasLength(3));
  });

  test('refreshing fetches the feed now', () async {
    final feed = subscribe();
    await feed.listCalendars();
    await feed.refresh();
    expect(server.requests, hasLength(2));
  });

  test('an address that is no calendar is refused', () async {
    await expectLater(
      subscribe('https://feeds.example.org/missing.ics').verify(),
      throwsA(isA<ProviderException>()),
    );
    server.feed = '<html>Sign in</html>';
    await expectLater(subscribe().verify(), throwsA(isA<ProviderException>()));
  });

  test('nothing can be written', () async {
    final feed = subscribe();
    final content = EventContent(
      title: 'Mine',
      startUtc: DateTime.utc(2026, 10, 5, 9),
      endUtc: DateTime.utc(2026, 10, 5, 10),
    );
    await expectLater(
      feed.createEvent(
        NewEvent(
          calendarId: 'https://feeds.example.org/school.ics',
          content: content,
        ),
      ),
      throwsA(isA<ProviderException>()),
    );
    await expectLater(
      feed.cancelEvent('christmas@example.org'),
      throwsA(isA<ProviderException>()),
    );
  });
}
