// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

const _ms =
    '<?xml version="1.0"?><multistatus xmlns="DAV:" '
    'xmlns:C="urn:ietf:params:xml:ns:caldav">';

String _response(String href, String props) =>
    '<response><href>$href</href><propstat><prop>$props</prop>'
    '<status>HTTP/1.1 200 OK</status></propstat></response>';

/// A CalDAV server like Radicale: found through `/.well-known/caldav`, its
/// calendar home under the user, and no scheduling unless [schedules].
class FakeServer {
  FakeServer({this.schedules = false});

  final bool schedules;
  final requests = <http.Request>[];
  final stored = <String, String>{};

  late final client = MockClient((r) async {
    requests.add(r);
    final key = '${r.method} ${r.url.path} ${r.headers['depth'] ?? ''}';
    return switch (key) {
      'PROPFIND /.well-known/caldav 0' => http.Response(
        '',
        301,
        headers: {'location': 'http://dav.example.org/dav/'},
      ),
      'PROPFIND /dav/ 0' => http.Response(
        '$_ms${_response('/dav/', '<current-user-principal><href>/dav/me/</href></current-user-principal>')}</multistatus>',
        207,
      ),
      'PROPFIND /dav/me/ 0' => http.Response(
        '$_ms${_response('/dav/me/', '<C:calendar-home-set><href>/dav/me/</href></C:calendar-home-set>'
            '<C:calendar-user-address-set><href>mailto:me@example.org</href></C:calendar-user-address-set>'
            '${schedules ? '<C:schedule-outbox-URL><href>/dav/me/outbox/</href></C:schedule-outbox-URL>' : ''}')}</multistatus>',
        207,
      ),
      'PROPFIND /dav/me/ 1' => http.Response(
        '$_ms${_response('/dav/me/', '<resourcetype><collection/></resourcetype>')}'
        '${_response('/dav/me/work/', '<displayname>Work</displayname><resourcetype><collection/><C:calendar/></resourcetype>'
            '<current-user-privilege-set><privilege><all/></privilege></current-user-privilege-set>')}</multistatus>',
        207,
      ),
      'REPORT /dav/me/work/ 1' => http.Response(
        '$_ms${_response('/dav/me/work/weekly.ics', '<getetag>"e1"</getetag><C:calendar-data>'
            '${const HtmlEscape(HtmlEscapeMode.element).convert(_weekly)}</C:calendar-data>')}</multistatus>',
        207,
      ),
      _ when r.method == 'PUT' => () {
        stored[r.url.path] = r.body;
        return http.Response('', 201);
      }(),
      _ when r.method == 'GET' && stored.containsKey(r.url.path) =>
        http.Response(stored[r.url.path]!, 200, headers: {'etag': '"n1"'}),
      _ => http.Response('', 404),
    };
  });

  CalDavCalendarProvider provider() => CalDavCalendarProvider(
    accountId: 'me',
    password: 'secret',
    server: Uri.parse('http://dav.example.org/'),
    httpClient: client,
    newUid: () => 'new-uid',
  );
}

const _weekly =
    'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:weekly\r\n'
    'SUMMARY:Standup\r\nDTSTART;TZID=Europe/Berlin:20261012T090000\r\n'
    'DTEND;TZID=Europe/Berlin:20261012T091500\r\n'
    'RRULE:FREQ=WEEKLY;COUNT=4\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';

void main() {
  test('found through .well-known, its calendars in the home', () async {
    final server = FakeServer();
    final calendars = await server.provider().listCalendars();
    expect(
      [for (final c in calendars) (c.id, c.name, c.writable)],
      [('/dav/me/work/', 'Work', true)],
    );
    expect(server.requests.first.url.path, '/.well-known/caldav');
  });

  test('series are expanded on the device, in their zone', () async {
    final server = FakeServer();
    final events = await server.provider().listEvents(
      DateTime.utc(2026, 10, 1),
      DateTime.utc(2026, 11, 1),
    );
    expect(
      [for (final e in events) e.startUtc],
      [
        DateTime.utc(2026, 10, 12, 7),
        DateTime.utc(2026, 10, 19, 7),
        DateTime.utc(2026, 10, 26, 8),
      ],
    );
    expect(events.first.seriesId, isNotNull);
    expect(events.first.title, 'Standup');
    final report = server.requests.firstWhere((r) => r.method == 'REPORT');
    expect(report.body, isNot(contains('expand')));
  });

  test('a server that does not schedule takes no invitations', () async {
    final server = FakeServer();
    final caldav = server.provider();
    final calendar = (await caldav.listCalendars()).single;
    expect(calendar.canInvite, isFalse);
    final content = EventContent(
      title: 'Plan',
      startUtc: DateTime.utc(2026, 12, 1, 15),
      endUtc: DateTime.utc(2026, 12, 1, 16),
      attendeeEmails: ['someone@example.com'],
    );
    await expectLater(
      caldav.createEvent(NewEvent(calendarId: calendar.id, content: content)),
      throwsA(isA<ProviderException>()),
    );
    expect(server.stored, isEmpty);
    final plain = await caldav.createEvent(
      NewEvent(
        calendarId: calendar.id,
        content: EventContent(
          title: 'Plan',
          startUtc: content.startUtc,
          endUtc: content.endUtc,
        ),
      ),
    );
    expect(plain.title, 'Plan');
  });

  test('a server that schedules takes invitations', () async {
    final calendar = (await FakeServer(
      schedules: true,
    ).provider().listCalendars()).single;
    expect(calendar.canInvite, isTrue);
  });
}
