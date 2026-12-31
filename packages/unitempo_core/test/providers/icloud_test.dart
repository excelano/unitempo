// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

const _me = 'me@example.com';
const _home = '/1/calendars/home/';
const _family = '/1/calendars/family/';
const _feed = '/1/calendars/feed/';
final _homeId = Uri.encodeComponent(_home);

typedef Answer = (int, String, Map<String, String>);

/// A CalDAV server that answers from [routes], keyed by `METHOD path`, and
/// records every request.
class FakeDav {
  FakeDav(this.routes);

  final Map<String, Answer Function(http.Request)> routes;
  final requests = <http.Request>[];

  late final client = MockClient((request) async {
    requests.add(request);
    final route = routes['${request.method} ${request.url.path}'];
    if (route == null) return http.Response('', 404);
    final (status, body, headers) = route(request);
    return http.Response(body, status, headers: headers);
  });

  ICloudCalendarProvider provider({List<String> otherAddresses = const []}) =>
      ICloudCalendarProvider(
        accountId: _me,
        password: 'app-password',
        httpClient: client,
        newUid: () => 'new-uid',
        now: () => DateTime.utc(2026, 11, 23, 12),
        otherAddresses: () => otherAddresses,
      );

  http.Request last(String method) =>
      requests.lastWhere((r) => r.method == method);
}

String _multistatus(String responses) =>
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<multistatus xmlns="DAV:">$responses</multistatus>';

String _calendarResponse(
  String href,
  String name, {
  bool calendar = true,
  bool write = true,
  String comp = 'VEVENT',
  String extraType = '',
  String? color,
}) =>
    '<response><href>$href</href><propstat><prop>'
    '<displayname>$name</displayname>'
    '${color == null ? '' : '<calendar-color xmlns="http://apple.com/ns/ical/">$color</calendar-color>'}'
    '<resourcetype><collection/>'
    '${calendar ? '<calendar xmlns="urn:ietf:params:xml:ns:caldav"/>' : ''}'
    '$extraType</resourcetype>'
    '<supported-calendar-component-set xmlns="urn:ietf:params:xml:ns:caldav">'
    "<comp name='$comp'/></supported-calendar-component-set>"
    '<current-user-privilege-set><privilege><read/></privilege>'
    '${write ? '<privilege><write/></privilege><privilege><write-content/></privilege>' : ''}'
    '</current-user-privilege-set>'
    '</prop><status>HTTP/1.1 200 OK</status></propstat></response>';

String _dataResponse(String href, String ics, {String etag = '"e1"'}) =>
    '<response><href>$href</href><propstat><prop><getetag>$etag</getetag>'
    '<calendar-data xmlns="urn:ietf:params:xml:ns:caldav">'
    '${const HtmlEscape(HtmlEscapeMode.element).convert(ics)}'
    '</calendar-data></prop><status>HTTP/1.1 200 OK</status></propstat></response>';

String _ics(List<String> events) => [
  'BEGIN:VCALENDAR',
  'VERSION:2.0',
  'PRODID:-//Apple Inc.//iCloud//EN',
  ...events,
  'END:VCALENDAR',
  '',
].join('\r\n');

const _principal = '/1/principal/';
final _principalLine = ':$_principal';

Map<String, Answer Function(http.Request)> _discovery() => {
  'PROPFIND /': (_) => (
    207,
    _multistatus(
      '<response><href>/</href><propstat><prop><current-user-principal>'
      '<href>$_principal</href></current-user-principal></prop>'
      '<status>HTTP/1.1 200 OK</status></propstat></response>',
    ),
    const {},
  ),
  'PROPFIND $_principal': (_) => (
    207,
    _multistatus(
      '<response><href>$_principal</href><propstat><prop>'
      '<calendar-home-set xmlns="urn:ietf:params:xml:ns:caldav">'
      '<href xmlns="DAV:">https://p1-caldav.example.com/1/calendars/</href>'
      '</calendar-home-set>'
      '<calendar-user-address-set xmlns="urn:ietf:params:xml:ns:caldav">'
      '<href xmlns="DAV:">$_principal</href>'
      '<href xmlns="DAV:">mailto:$_me</href>'
      '<href xmlns="DAV:">mailto:me@icloud.example</href>'
      '</calendar-user-address-set>'
      '<schedule-outbox-URL xmlns="urn:ietf:params:xml:ns:caldav">'
      '<href xmlns="DAV:">/1/outbox/</href></schedule-outbox-URL></prop>'
      '<status>HTTP/1.1 200 OK</status></propstat></response>',
    ),
    const {},
  ),
  'PROPFIND /1/calendars/': (_) => (
    207,
    _multistatus(
      _calendarResponse('/1/calendars/', 'Me', calendar: false) +
          _calendarResponse(_home, 'Home', color: '#FF2968FF') +
          _calendarResponse(_family, 'Family', write: false) +
          _calendarResponse('/1/calendars/tasks/', 'Reminders', comp: 'VTODO') +
          _calendarResponse(
            _feed,
            'School',
            calendar: false,
            write: false,
            extraType: '<subscribed xmlns="http://calendarserver.org/ns/"/>',
          ) +
          _calendarResponse(
            '/1/calendars/inbox/',
            '',
            calendar: false,
            extraType:
                '<schedule-inbox xmlns="urn:ietf:params:xml:ns:caldav"/>',
          ),
    ),
    const {},
  ),
};

final _homeEvents = _multistatus(
  _dataResponse(
        '${_home}plain.ics',
        _ics([
          'BEGIN:VEVENT',
          'UID:plain',
          'SUMMARY:Focus',
          'LOCATION:',
          'DTSTART:20261203T140000Z',
          'DTEND:20261203T150000Z',
          'END:VEVENT',
        ]),
      ) +
      _dataResponse(
        '${_home}weekly.ics',
        _ics([
          for (final day in ['06', '13']) ...[
            'BEGIN:VEVENT',
            'UID:weekly',
            'SUMMARY:Sync',
            'DTSTART;TZID=America/Chicago:202612${day}T090000',
            'DTEND;TZID=America/Chicago:202612${day}T100000',
            'RECURRENCE-ID:202612${day}T150000Z',
            'ORGANIZER;CN=Me;EMAIL=$_me$_principalLine',
            'ATTENDEE;CN=Me;PARTSTAT=ACCEPTED;ROLE=CHAIR;EMAIL=$_me$_principalLine',
            'ATTENDEE;CN=Maria;PARTSTAT=ACCEPTED;ROLE=REQ-PARTICIPANT;'
                'SCHEDULE-STATUS=2.0:mailto:maria@example.com',
            'ATTENDEE;CUTYPE=ROOM;PARTSTAT=ACCEPTED:mailto:room4@example.com',
            'LOCATION:Room 4',
            'URL:https://meet.example.com/sync',
            'END:VEVENT',
          ],
        ]),
      ) +
      _dataResponse(
        '$_home${Uri.encodeComponent('k65@google.com')}.ics',
        _ics([
          'BEGIN:VEVENT',
          'UID:k65@google.com',
          'SUMMARY:Roadmap',
          'DTSTART:20261204T150000Z',
          'DTEND:20261204T153000Z',
          'ORGANIZER;CN=Troop;EMAIL=troop@gmail.example;SCHEDULE-AGENT=NONE:'
              'mailto:troop@gmail.example',
          'ATTENDEE;CN=me@example.com;PARTSTAT=NEEDS-ACTION;RSVP=TRUE;'
              'SCHEDULE-AGENT=NONE:mailto:me@example.com',
          'END:VEVENT',
        ]),
      ) +
      _dataResponse(
        '${_home}offsite.ics',
        _ics([
          'BEGIN:VEVENT',
          'UID:offsite@example.com',
          'SUMMARY:Offsite',
          'DTSTART:20261207T150000Z',
          'DTEND:20261207T160000Z',
          'ORGANIZER;SCHEDULE-AGENT=NONE:mailto:boss@example.com',
          'ATTENDEE;PARTSTAT=TENTATIVE;SCHEDULE-AGENT=NONE:mailto:me@work.example',
          'ATTENDEE;PARTSTAT=ACCEPTED:mailto:colleague@example.com',
          'END:VEVENT',
        ]),
      ) +
      _dataResponse(
        '${_home}holiday.ics',
        _ics([
          'BEGIN:VEVENT',
          'UID:holiday',
          'SUMMARY:Holiday',
          'DTSTART;VALUE=DATE:20261226',
          'DTEND;VALUE=DATE:20261227',
          'END:VEVENT',
        ]),
      ) +
      _dataResponse(
        '${_home}called-off.ics',
        _ics([
          'BEGIN:VEVENT',
          'UID:called-off@google.com',
          'SUMMARY:Called off',
          'STATUS:CANCELLED',
          'DTSTART:20261208T150000Z',
          'DTEND:20261208T160000Z',
          'ORGANIZER;SCHEDULE-AGENT=NONE:mailto:troop@gmail.example',
          'ATTENDEE;PARTSTAT=ACCEPTED;SCHEDULE-AGENT=NONE:mailto:$_me',
          'END:VEVENT',
        ]),
      ) +
      _dataResponse(
        '${_home}gone.ics',
        _ics([
          'BEGIN:VEVENT',
          'UID:gone',
          'SUMMARY:Gone',
          'STATUS:CANCELLED',
          'DTSTART:20261203T160000Z',
          'DTEND:20261203T170000Z',
          'END:VEVENT',
        ]),
      ),
);

final _familyEvents = _multistatus(
  _dataResponse(
    '${_family}trip.ics',
    _ics([
      'BEGIN:VEVENT',
      'UID:trip',
      'SUMMARY:Trip',
      'DTSTART:20261205T150000Z',
      'DTEND:20261205T160000Z',
      'ORGANIZER;EMAIL=$_me$_principalLine',
      'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:$_me',
      'END:VEVENT',
    ]),
  ),
);

void main() {
  group('reading', () {
    late FakeDav dav;
    late ICloudCalendarProvider icloud;
    setUp(() {
      dav = FakeDav({
        ..._discovery(),
        'REPORT $_home': (_) => (207, _homeEvents, const {}),
        'REPORT $_family': (_) => (207, _familyEvents, const {}),
      });
      icloud = dav.provider();
    });

    test('finds the event calendars behind the partition host', () async {
      final calendars = await icloud.listCalendars();
      expect(
        [for (final c in calendars) (c.id, c.name, c.writable)],
        [(_home, 'Home', true), (_family, 'Family', false)],
      );
      expect([for (final c in calendars) c.color], [0xFFFF2968, null]);
      expect(dav.requests.last.body, contains('calendar-color'));
      expect(dav.requests.last.url.host, 'p1-caldav.example.com');
      expect(
        dav.requests.first.headers['authorization'],
        'Basic ${base64.encode(utf8.encode('$_me:app-password'))}',
      );
    });

    test('asks the server to expand series in the range', () async {
      await icloud.listEvents(
        DateTime.utc(2026, 12, 1),
        DateTime.utc(2027, 1, 1),
      );
      final report = dav.requests.firstWhere((r) => r.method == 'REPORT');
      expect(report.headers['depth'], '1');
      expect(
        report.body,
        contains('<c:expand start="20261201T000000Z" end="20270101T000000Z"/>'),
      );
      expect(
        report.body,
        contains(
          '<c:time-range start="20261201T000000Z" end="20270101T000000Z"/>',
        ),
      );
    });

    group('events', () {
      late List<CalendarEvent> events;
      setUp(() async {
        events = await icloud.listEvents(
          DateTime.utc(2026, 12, 1),
          DateTime.utc(2027, 1, 1),
        );
      });
      CalendarEvent byTitle(String t) => events.firstWhere((e) => e.title == t);

      test('cancelled events are left out, but not cancelled copies', () {
        expect(events.map((e) => e.title), isNot(contains('Gone')));
        expect(byTitle('Called off').cancelled, isTrue);
        expect(byTitle('Roadmap').cancelled, isFalse);
        expect(events.where((e) => e.title == 'Sync'), hasLength(2));
      });

      test('a plain event of the user', () {
        final focus = byTitle('Focus');
        expect(focus.providerId, '$_homeId/plain.ics');
        expect(focus.startUtc, DateTime.utc(2026, 12, 3, 14));
        expect(focus.isPlain, isTrue);
        expect(focus.location, isNull);
        expect(focus.calendarId, _home);
      });

      test('an occurrence of the user\'s series, in UTC from its zone', () {
        final sync = events.where((e) => e.title == 'Sync').toList();
        expect(
          [for (final e in sync) e.startUtc],
          [DateTime.utc(2026, 12, 6, 15), DateTime.utc(2026, 12, 13, 15)],
        );
        final first = sync.first;
        expect(first.providerId, '$_homeId/weekly.ics@20261206T150000Z');
        expect(first.seriesId, '$_homeId/weekly.ics');
        expect(first.userIsOrganizer, isTrue);
        expect(first.organizerEmail, _me);
        expect(first.answersByMailMayBeMissing, isTrue);
        expect(byTitle('Focus').answersByMailMayBeMissing, isFalse);
        expect(byTitle('Roadmap').answersByMailMayBeMissing, isFalse);
        expect(first.location, 'Room 4');
        expect(first.onlineMeetingUrl, 'https://meet.example.com/sync');
        expect(
          [for (final a in first.attendees) (a.email, a.name, a.status)],
          [('maria@example.com', 'Maria', AttendeeStatus.accepted)],
        );
      });

      test('an invitation added by Apple\'s apps is answered by mail', () {
        final roadmap = byTitle('Roadmap');
        expect(roadmap.providerId, '$_homeId/k65%40google.com.ics');
        expect(roadmap.isInvitation, isTrue);
        expect(roadmap.awaitingAnswer, isTrue);
        expect(roadmap.canRespond, isTrue);
        expect(roadmap.answerByMail, isTrue);
        expect(roadmap.organizerEmail, 'troop@gmail.example');
        expect([for (final a in roadmap.attendees) a.email], [_me]);
      });

      test('an invitation added by Apple\'s apps to an address iCloud does not '
          'list is still the user\'s', () {
        final offsite = byTitle('Offsite');
        expect(offsite.isInvitation, isTrue);
        expect(offsite.answerByMail, isTrue);
        expect(offsite.userResponse, Response.tentative);
      });

      test('the user\'s own meetings are not answered by mail', () {
        expect(events.where((e) => e.answerByMail).map((e) => e.title), {
          'Roadmap',
          'Offsite',
          'Called off',
        });
      });

      test('an all-day event keeps its date as a UTC day', () {
        final holiday = byTitle('Holiday');
        expect(holiday.allDay, isTrue);
        expect(holiday.startUtc, DateTime.utc(2026, 12, 26));
        expect(holiday.endUtc, DateTime.utc(2026, 12, 27));
      });

      test(
        'nothing on a read-only calendar is the user\'s own or an invitation',
        () {
          final trip = byTitle('Trip');
          expect(trip.userIsOrganizer, isFalse);
          expect(trip.isInvitation, isFalse);
        },
      );
    });

    test('a refused sign-in is a provider error with its status', () async {
      final refused = FakeDav({
        'PROPFIND /': (_) => (401, 'Unauthorized', const {}),
      });
      await expectLater(
        refused.provider().listCalendars(),
        throwsA(
          isA<ProviderException>().having(
            (e) => e.statusCode,
            'statusCode',
            401,
          ),
        ),
      );
    });
  });

  group('writing', () {
    final start = DateTime.utc(2026, 12, 3, 16);
    final end = DateTime.utc(2026, 12, 3, 16, 30);
    const newHref = '${_home}new-uid.ics';

    Map<String, Answer Function(http.Request)> withHome(
      Map<String, Answer Function(http.Request)> more,
    ) => {..._discovery(), ...more};

    test('a plain event is written in UTC with no organizer', () async {
      String? written;
      final dav = FakeDav(
        withHome({
          'PUT $newHref': (r) {
            written = r.body;
            return (201, '', const {'etag': '"e1"'});
          },
          'GET $newHref': (_) => (200, written!, const {'etag': '"e1"'}),
        }),
      );
      final event = await dav.provider().createEvent(
        NewEvent(
          calendarId: _home,
          content: EventContent(title: 'Focus', startUtc: start, endUtc: end),
        ),
      );
      final put = dav.last('PUT');
      expect(put.headers['if-none-match'], '*');
      expect(put.headers['content-type'], startsWith('text/calendar'));
      expect(written, contains('UID:new-uid\r\n'));
      expect(written, contains('DTSTART:20261203T160000Z\r\n'));
      expect(written, contains('DTEND:20261203T163000Z\r\n'));
      expect(written, contains('SUMMARY:Focus\r\n'));
      expect(written, isNot(contains('ORGANIZER')));
      expect(event.providerId, '$_homeId/new-uid.ics');
      expect(event.isPlain, isTrue);
    });

    test(
      'an invitation series names the organizer, attendees and rule',
      () async {
        String? written;
        final dav = FakeDav(
          withHome({
            'PUT $newHref': (r) {
              written = r.body;
              return (201, '', const {});
            },
            'GET $newHref': (_) => (200, written!, const {'etag': '"e1"'}),
          }),
        );
        await dav.provider().createEvent(
          NewEvent(
            calendarId: _home,
            content: EventContent(
              title: 'Sync, weekly',
              startUtc: start,
              endUtc: end,
              attendeeEmails: ['maria@example.com'],
              location: 'Room 4',
              onlineMeetingUrl: 'https://meet.example.com/x',
              courtesyLine: courtesyLine(start),
            ),
            recurrence: UtcRecurrence(
              frequency: RecurrenceFrequency.weekly,
              weekdays: {DateTime.thursday},
              count: 4,
            ),
          ),
        );
        final event = IcalComponent.parse(written!).components.single;
        expect(event.text('SUMMARY'), 'Sync, weekly');
        expect(
          event.property('RRULE')!.value,
          'FREQ=WEEKLY;INTERVAL=1;BYDAY=TH;COUNT=4',
        );
        expect(event.property('ORGANIZER')!.value, 'mailto:$_me');
        expect(
          [
            for (final a in event.all('ATTENDEE'))
              (a.value, a.params['PARTSTAT']),
          ],
          [
            ('mailto:$_me', 'ACCEPTED'),
            ('mailto:maria@example.com', 'NEEDS-ACTION'),
          ],
        );
        expect(event.text('LOCATION'), 'Room 4');
        expect(
          event.text('DESCRIPTION'),
          '${courtesyLine(start)}\n\nhttps://meet.example.com/x',
        );
      },
    );

    final existing = _ics([
      'BEGIN:VEVENT',
      'UID:sync',
      'SEQUENCE:2',
      'DTSTAMP:20261120T100000Z',
      'SUMMARY:Sync',
      'DTSTART;TZID=America/Chicago:20261203T090000',
      'DTEND;TZID=America/Chicago:20261203T093000',
      'ORGANIZER;CN=Me;EMAIL=$_me$_principalLine',
      'ATTENDEE;CN=Me;PARTSTAT=ACCEPTED;ROLE=CHAIR;EMAIL=$_me$_principalLine',
      'ATTENDEE;CN=Maria;PARTSTAT=ACCEPTED;SCHEDULE-STATUS=2.0:mailto:maria@example.com',
      'ATTENDEE;PARTSTAT=DECLINED:mailto:jon@example.org',
      'LOCATION:Room 4',
      'X-APPLE-TRAVEL-ADVISORY-BEHAVIOR:AUTOMATIC',
      'BEGIN:VALARM',
      'ACTION:DISPLAY',
      'TRIGGER:-PT15M',
      'END:VALARM',
      'END:VEVENT',
    ]);

    test(
      'an edit rewrites times in UTC and keeps what it does not change',
      () async {
        String? written;
        final dav = FakeDav(
          withHome({
            'GET ${_home}sync.ics': (_) =>
                (200, written ?? existing, const {'etag': '"e7"'}),
            'PUT ${_home}sync.ics': (r) {
              written = r.body;
              return (204, '', const {'etag': '"e8"'});
            },
          }),
        );
        final updated = await dav.provider().updateEvent(
          '$_homeId/sync.ics',
          EventContent(
            title: 'Sync, moved',
            startUtc: DateTime.utc(2026, 12, 3, 17),
            endUtc: DateTime.utc(2026, 12, 3, 17, 30),
            attendeeEmails: ['Maria@example.com', 'lena@example.de'],
            courtesyLine: courtesyLine(DateTime.utc(2026, 12, 3, 17)),
          ),
        );
        expect(dav.last('PUT').headers['if-match'], '"e7"');
        final event = IcalComponent.parse(written!).components.single;
        expect(event.property('DTSTART')!.params, isEmpty);
        expect(event.property('DTSTART')!.value, '20261203T170000Z');
        expect(event.property('DTEND')!.value, '20261203T173000Z');
        expect(event.text('SUMMARY'), 'Sync, moved');
        expect(event.property('SEQUENCE')!.value, '3');
        expect(event.property('DTSTAMP')!.value, '20261123T120000Z');
        expect(event.property('LOCATION'), isNull);
        expect(event.property('X-APPLE-TRAVEL-ADVISORY-BEHAVIOR'), isNotNull);
        expect(event.components.single.name, 'VALARM');
        expect(
          [
            for (final a in event.all('ATTENDEE'))
              (a.value, a.params['PARTSTAT']),
          ],
          [
            (_principal, 'ACCEPTED'),
            ('mailto:maria@example.com', 'ACCEPTED'),
            ('mailto:lena@example.de', 'NEEDS-ACTION'),
          ],
        );
        expect(updated.startUtc, DateTime.utc(2026, 12, 3, 17));
      },
    );

    test('an occurrence cannot be edited on its own', () async {
      final dav = FakeDav(withHome({}));
      await expectLater(
        dav.provider().updateEvent(
          '$_homeId/weekly.ics@20261206T150000Z',
          EventContent(title: 'x', startUtc: start, endUtc: end),
        ),
        throwsA(isA<ProviderException>()),
      );
    });

    test('cancelling deletes the event with its etag', () async {
      final dav = FakeDav(
        withHome({
          'GET ${_home}sync.ics': (_) =>
              (200, existing, const {'etag': '"e7"'}),
          'DELETE ${_home}sync.ics': (_) => (204, '', const {}),
        }),
      );
      await dav.provider().cancelEvent('$_homeId/sync.ics');
      expect(dav.last('DELETE').headers['if-match'], '"e7"');
    });

    test(
      'cancelling one occurrence adds an EXDATE in the series\' zone',
      () async {
        final series = _ics([
          'BEGIN:VEVENT',
          'UID:weekly',
          'SEQUENCE:0',
          'SUMMARY:Sync',
          'DTSTART;TZID=America/Chicago:20261206T090000',
          'DTEND;TZID=America/Chicago:20261206T100000',
          'RRULE:FREQ=WEEKLY;COUNT=4',
          'END:VEVENT',
          'BEGIN:VEVENT',
          'UID:weekly',
          'RECURRENCE-ID;TZID=America/Chicago:20261213T090000',
          'SUMMARY:Sync, moved once',
          'DTSTART;TZID=America/Chicago:20261213T110000',
          'DTEND;TZID=America/Chicago:20261213T120000',
          'END:VEVENT',
        ]);
        String? written;
        final dav = FakeDav(
          withHome({
            'GET ${_home}weekly.ics': (_) =>
                (200, series, const {'etag': '"s1"'}),
            'PUT ${_home}weekly.ics': (r) {
              written = r.body;
              return (204, '', const {});
            },
          }),
        );
        await dav.provider().cancelOccurrence(
          '$_homeId/weekly.ics',
          DateTime.utc(2026, 12, 13, 15),
        );
        expect(dav.last('PUT').headers['if-match'], '"s1"');
        final calendar = IcalComponent.parse(written!);
        expect(calendar.components, hasLength(1));
        final master = calendar.components.single;
        final exdate = master.property('EXDATE')!;
        expect(exdate.params['TZID'], 'America/Chicago');
        expect(exdate.value, '20261213T090000');
        expect(master.property('SEQUENCE')!.value, '1');
      },
    );

    test('an occurrence is read from its series', () async {
      final series = _ics([
        'BEGIN:VEVENT',
        'UID:weekly',
        'SUMMARY:Sync',
        'DTSTART:20261206T150000Z',
        'DTEND:20261206T160000Z',
        'RRULE:FREQ=WEEKLY;COUNT=4',
        'END:VEVENT',
      ]);
      final dav = FakeDav(
        withHome({
          'GET ${_home}weekly.ics': (_) =>
              (200, series, const {'etag': '"s1"'}),
        }),
      );
      final occurrence = await dav.provider().getEvent(
        '$_homeId/weekly.ics@20261220T150000Z',
      );
      expect(occurrence.startUtc, DateTime.utc(2026, 12, 20, 15));
      expect(occurrence.endUtc, DateTime.utc(2026, 12, 20, 16));
      expect(occurrence.seriesId, '$_homeId/weekly.ics');
    });

    test('the account\'s mail addresses, as iCloud lists them', () async {
      final dav = FakeDav(withHome({}));
      expect(await dav.provider().mailAddresses(), [_me, 'me@icloud.example']);
    });

    group('answering by mail', () {
      final invitation = _ics([
        'BEGIN:VEVENT',
        'UID:k65@google.com',
        'SUMMARY:Roadmap',
        'SEQUENCE:3',
        'DTSTART:20261204T150000Z',
        'DTEND:20261204T153000Z',
        'ORGANIZER;CN=Troop;EMAIL=troop@gmail.example;SCHEDULE-AGENT=NONE:'
            'mailto:troop@gmail.example',
        'ATTENDEE;CN=me@example.com;PARTSTAT=NEEDS-ACTION;RSVP=TRUE;'
            'SCHEDULE-AGENT=NONE:mailto:me@example.com',
        'X-APPLE-TRAVEL-ADVISORY-BEHAVIOR:AUTOMATIC',
        'BEGIN:VALARM',
        'TRIGGER:-PT15M',
        'ACTION:DISPLAY',
        'END:VALARM',
        'END:VEVENT',
      ]);
      final series = _ics([
        'BEGIN:VEVENT',
        'UID:weekly@google.com',
        'SUMMARY:Weekly',
        'DTSTART;TZID=America/Chicago:20261207T110000',
        'DTEND;TZID=America/Chicago:20261207T113000',
        'RRULE:FREQ=WEEKLY;COUNT=4',
        'ORGANIZER;SCHEDULE-AGENT=NONE:mailto:troop@gmail.example',
        'ATTENDEE;PARTSTAT=NEEDS-ACTION;SCHEDULE-AGENT=NONE:mailto:me@icloud.example',
        'END:VEVENT',
      ]);
      final shared = _ics([
        'BEGIN:VEVENT',
        'UID:shared@exchange.example',
        'SUMMARY:Interview',
        'DTSTART:20261204T150000Z',
        'DTEND:20261204T160000Z',
        'ORGANIZER;SCHEDULE-AGENT=NONE:mailto:jonas@uni.example',
        'ATTENDEE;CN=Marten;PARTSTAT=ACCEPTED;SCHEDULE-AGENT=NONE:'
            'mailto:marten@uni.example',
        'ATTENDEE;PARTSTAT=NEEDS-ACTION;RSVP=TRUE;SCHEDULE-AGENT=NONE:'
            'mailto:me@mail.example',
        'END:VEVENT',
      ]);
      final href = '$_home${Uri.encodeComponent('k65@google.com')}.ics';
      final id = '$_homeId/${Uri.encodeComponent('k65@google.com.ics')}';
      final sharedId = '$_homeId/shared.ics';
      late FakeDav dav;
      setUp(() {
        dav = FakeDav(
          withHome({
            'GET ${_home}shared.ics': (_) =>
                (200, shared, const {'etag': '"s1"'}),
            'PUT ${_home}shared.ics': (_) => (204, '', const {}),
            'GET $href': (_) => (200, invitation, const {'etag': '"i1"'}),
            'PUT $href': (_) => (204, '', const {}),
            'GET ${_home}weekly.ics': (_) =>
                (200, series, const {'etag': '"w1"'}),
            'PUT ${_home}weekly.ics': (_) => (204, '', const {}),
          }),
        );
      });

      test('the invitation as the answer needs it', () async {
        final mail = await dav.provider().mailInvitation(id);
        expect(mail.uid, 'k65@google.com');
        expect(mail.sequence, 3);
        expect(mail.organizer, 'troop@gmail.example');
        expect(mail.title, 'Roadmap');
        expect(mail.startUtc, DateTime.utc(2026, 12, 4, 15));
        expect(mail.recurrenceId, isNull);
        expect(mail.invitedAddress, _me);
      });

      test('on a copy where Apple\'s apps marked every attendee, the user is '
          'the attendee with one of the user\'s other addresses', () async {
        final icloud = dav.provider(otherAddresses: ['Me@Mail.example']);
        final mail = await icloud.mailInvitation(sharedId);
        expect(mail.invitedAddress, 'me@mail.example');
        await icloud.saveAnswer(sharedId, Response.accepted);
        final event = IcalComponent.parse(
          dav.last('PUT').body,
        ).components.single;
        expect(
          {
            for (final a in event.all('ATTENDEE'))
              icalAddress(a): a.params['PARTSTAT'],
          },
          {'marten@uni.example': 'ACCEPTED', 'me@mail.example': 'ACCEPTED'},
        );
        expect(event.all('ATTENDEE').last.params.containsKey('RSVP'), isFalse);
      });

      test('a copy with several marked attendees and none of the user\'s '
          'addresses is not the user\'s to answer', () async {
        await expectLater(
          dav.provider().mailInvitation(sharedId),
          throwsA(isA<ProviderException>()),
        );
        await expectLater(
          dav.provider().saveAnswer(sharedId, Response.accepted),
          throwsA(isA<ProviderException>()),
        );
        expect(dav.requests.where((r) => r.method == 'PUT'), isEmpty);
      });

      test('one occurrence carries its RECURRENCE-ID', () async {
        final mail = await dav.provider().mailInvitation(
          '$_homeId/weekly.ics@20261214T170000Z',
        );
        expect(mail.uid, 'weekly@google.com');
        expect(mail.sequence, 0);
        expect(mail.recurrenceId, DateTime.utc(2026, 12, 14, 17));
        expect(mail.startUtc, DateTime.utc(2026, 12, 14, 17));
        expect(mail.invitedAddress, 'me@icloud.example');
      });

      test(
        'the answer is saved on the copy, leaving the rest as it was',
        () async {
          await dav.provider().saveAnswer(id, Response.accepted);
          final put = dav.last('PUT');
          expect(put.headers['if-match'], '"i1"');
          final event = IcalComponent.parse(put.body).components.single;
          final me = event.property('ATTENDEE')!;
          expect(me.params['PARTSTAT'], 'ACCEPTED');
          expect(me.params['SCHEDULE-AGENT'], 'NONE');
          expect(me.params.containsKey('RSVP'), isFalse);
          expect(event.text('SEQUENCE'), '3');
          expect(event.text('X-APPLE-TRAVEL-ADVISORY-BEHAVIOR'), 'AUTOMATIC');
          expect(event.components.single.name, 'VALARM');
        },
      );

      test(
        'an answer to one occurrence is saved as an override in the series\' zone',
        () async {
          await dav.provider().saveAnswer(
            '$_homeId/weekly.ics@20261214T170000Z',
            Response.declined,
          );
          final events = IcalComponent.parse(dav.last('PUT').body).components;
          expect(events, hasLength(2));
          final master = events.first;
          expect(
            master.property('ATTENDEE')!.params['PARTSTAT'],
            'NEEDS-ACTION',
          );
          final override = events.last;
          final rid = override.property('RECURRENCE-ID')!;
          expect(rid.params['TZID'], 'America/Chicago');
          expect(rid.value, '20261214T110000');
          expect(override.property('RRULE'), isNull);
          expect(override.text('DTSTART'), '20261214T170000Z');
          expect(override.text('DTEND'), '20261214T173000Z');
          expect(override.text('UID'), 'weekly@google.com');
          expect(override.property('ATTENDEE')!.params['PARTSTAT'], 'DECLINED');
          final ics = IcalComponent.parse(dav.last('PUT').body);
          expect(icalInstant(rid, ics), DateTime.utc(2026, 12, 14, 17));
        },
      );
    });

    test('an answer to one day of an all-day series is saved as a day', () async {
      final days = _ics([
        'BEGIN:VEVENT',
        'UID:retreat@google.com',
        'SUMMARY:Retreat',
        'DTSTART;VALUE=DATE:20261207',
        'DTEND;VALUE=DATE:20261208',
        'RRULE:FREQ=WEEKLY;COUNT=4',
        'ORGANIZER;SCHEDULE-AGENT=NONE:mailto:troop@gmail.example',
        'ATTENDEE;PARTSTAT=NEEDS-ACTION;SCHEDULE-AGENT=NONE:mailto:me@icloud.example',
        'END:VEVENT',
      ]);
      final dav = FakeDav(
        withHome({
          'GET ${_home}retreat.ics': (_) => (200, days, const {'etag': '"r1"'}),
          'PUT ${_home}retreat.ics': (_) => (204, '', const {}),
        }),
      );
      await dav.provider().saveAnswer(
        '$_homeId/retreat.ics@20261214T000000Z',
        Response.declined,
      );
      final override = IcalComponent.parse(
        dav.last('PUT').body,
      ).components.last;
      for (final (name, value) in [
        ('RECURRENCE-ID', '20261214'),
        ('DTSTART', '20261214'),
        ('DTEND', '20261215'),
      ]) {
        final property = override.property(name)!;
        expect((property.params['VALUE'], property.value), ('DATE', value));
      }
    });

    test(
      'an occurrence with its own changes is still part of its series',
      () async {
        final series = _ics([
          'BEGIN:VEVENT',
          'UID:weekly',
          'SUMMARY:Sync',
          'DTSTART:20261206T150000Z',
          'DTEND:20261206T160000Z',
          'RRULE:FREQ=WEEKLY;COUNT=4',
          'END:VEVENT',
          'BEGIN:VEVENT',
          'UID:weekly',
          'RECURRENCE-ID:20261213T150000Z',
          'SUMMARY:Sync',
          'DTSTART:20261213T150000Z',
          'DTEND:20261213T160000Z',
          'END:VEVENT',
        ]);
        final dav = FakeDav(
          withHome({
            'GET ${_home}weekly.ics': (_) =>
                (200, series, const {'etag': '"s1"'}),
          }),
        );
        final occurrence = await dav.provider().getEvent(
          '$_homeId/weekly.ics@20261213T150000Z',
        );
        expect(occurrence.seriesId, '$_homeId/weekly.ics');
        expect(occurrence.providerId, '$_homeId/weekly.ics@20261213T150000Z');
      },
    );

    group('copies of invitations received by mail', () {
      String file(String method, List<String> lines) => [
        'BEGIN:VCALENDAR',
        'VERSION:2.0',
        'PRODID:-//Microsoft Corporation//Outlook 16.0 MIMEDIR//EN',
        'METHOD:$method',
        'BEGIN:VTIMEZONE',
        'TZID:Central Standard Time',
        'BEGIN:STANDARD',
        'DTSTART:16010101T020000',
        'TZOFFSETFROM:-0500',
        'TZOFFSETTO:-0600',
        'END:STANDARD',
        'END:VTIMEZONE',
        'BEGIN:VEVENT',
        ...lines,
        'END:VEVENT',
        'END:VCALENDAR',
        '',
      ].join('\r\n');
      List<String> event({int sequence = 0, String start = '090000'}) => [
        'UID:040000008200E00074C5B7101A82E008',
        'SEQUENCE:$sequence',
        'SUMMARY:Review',
        'DTSTART;TZID=Central Standard Time:20261210T$start',
        'DTEND;TZID=Central Standard Time:20261210T${(int.parse(start.substring(0, 2)) + 1).toString().padLeft(2, '0')}0000',
        'ORGANIZER;CN=Test:mailto:test@contoso.example',
        'ATTENDEE;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:mailto:me@work.example',
      ];
      final href =
          '$_home${Uri.encodeComponent('040000008200E00074C5B7101A82E008')}.ics';
      final copyId =
          '$_homeId/${Uri.encodeComponent('040000008200E00074C5B7101A82E008.ics')}';
      late FakeDav dav;
      String? stored;
      String? homeEvents;
      setUp(() {
        stored = null;
        homeEvents = null;
        dav = FakeDav(
          withHome({
            'GET $href': (_) => stored == null
                ? (404, '', const {})
                : (200, stored!, const {'etag': '"c1"'}),
            'PUT $href': (r) {
              stored = r.body;
              return (201, '', const {});
            },
            'REPORT $_home': (_) =>
                (207, _multistatus(homeEvents ?? ''), const {}),
          }),
        );
      });
      final invitation = ReceivedInvitation.parse(file('REQUEST', event()));
      String saved(List<String> lines) => _ics(lines);
      final organized = ['BEGIN:VEVENT', ...event(sequence: 1), 'END:VEVENT'];
      final imported = [
        'BEGIN:VEVENT',
        for (final line in event(sequence: 1))
          if (!line.startsWith('ORGANIZER') && !line.startsWith('ATTENDEE'))
            line,
        'END:VEVENT',
      ];
      IcalComponent copy() => IcalComponent.parse(
        stored!,
      ).components.firstWhere((c) => c.name == 'VEVENT');

      test(
        'an accepted invitation is saved as Apple\'s apps save it',
        () async {
          final icloud = dav.provider();
          expect(await icloud.findCopy(invitation), isNull);
          await icloud.saveCopy(
            _home,
            ReceivedInvitation.parse(file('REQUEST', event())),
            Response.accepted,
            'me@work.example',
          );
          expect(dav.last('PUT').headers['if-none-match'], '*');
          final saved = IcalComponent.parse(stored!);
          expect(saved.property('METHOD'), isNull);
          expect(saved.components.first.name, 'VTIMEZONE');
          final organizer = copy().property('ORGANIZER')!;
          expect(organizer.params['SCHEDULE-AGENT'], 'NONE');
          final me = copy().property('ATTENDEE')!;
          expect(me.params['PARTSTAT'], 'ACCEPTED');
          expect(me.params['SCHEDULE-AGENT'], 'NONE');
          expect(me.params.containsKey('RSVP'), isFalse);
          final found = await icloud.findCopy(invitation);
          expect(found?.id, copyId);
          expect(found?.sequence, 0);
          final read = await icloud.getEvent(copyId);
          expect(read.answerByMail, isTrue);
          expect(read.userResponse, Response.accepted);
          expect(read.startUtc, DateTime.utc(2026, 12, 10, 15));
        },
      );

      test('a copy another app saved under its own name is found by its UID, '
          'among the events around the invitation\'s time', () async {
        homeEvents = _dataResponse('${_home}A1B2.ics', saved(organized));
        final found = await dav.provider().findCopy(invitation);
        expect(found, (id: '$_homeId/A1B2.ics', sequence: 1));
        final report = dav.last('REPORT').body;
        expect(report, contains('start="20261209T150000Z"'));
        expect(report, contains('end="20261211T160000Z"'));
      });

      test('the invitation imported as a plain event is no copy, and the '
          'answer takes its place', () async {
        homeEvents = _dataResponse(
          '${_home}import.ics',
          saved(imported),
          etag: '"i1"',
        );
        dav.routes['DELETE ${_home}import.ics'] = (_) => (204, '', const {});
        final icloud = dav.provider();
        expect(await icloud.findCopy(invitation), isNull);
        await icloud.saveCopy(
          _home,
          invitation,
          Response.accepted,
          'me@work.example',
        );
        final delete = dav.last('DELETE');
        expect(delete.url.path, '${_home}import.ics');
        expect(delete.headers['if-match'], '"i1"');
        final put = dav.last('PUT');
        expect(put.url.path, href);
        expect(put.headers['if-none-match'], '*');
        expect(
          dav.requests.indexOf(delete),
          lessThan(dav.requests.indexOf(put)),
        );
        expect(copy().property('ORGANIZER'), isNotNull);
        expect(copy().property('ATTENDEE')!.params['PARTSTAT'], 'ACCEPTED');
      });

      test('the invitation imported into another calendar leaves it for '
          'the answer in the calendar chosen', () async {
        const work = '/1/calendars/work/';
        dav.routes.addAll({
          'PROPFIND /1/calendars/': (_) => (
            207,
            _multistatus(
              _calendarResponse(_home, 'Home') +
                  _calendarResponse(work, 'Work'),
            ),
            const {},
          ),
          'REPORT $work': (_) => (
            207,
            _multistatus(
              _dataResponse('${work}import.ics', saved(imported), etag: '"i1"'),
            ),
            const {},
          ),
          'DELETE ${work}import.ics': (_) => (204, '', const {}),
        });
        await dav.provider().saveCopy(
          _home,
          invitation,
          Response.accepted,
          'me@work.example',
        );
        expect(stored, isNotNull);
        expect(dav.last('PUT').headers['if-none-match'], '*');
        final delete = dav.last('DELETE');
        expect(delete.url.path, '${work}import.ics');
        expect(delete.headers['if-match'], '"i1"');
        expect(
          dav.requests.indexOf(delete),
          lessThan(dav.requests.indexOf(dav.last('PUT'))),
        );
      });

      test('an answer from an address not invited is added as its own '
          'attendee', () async {
        await dav.provider().saveCopy(
          _home,
          ReceivedInvitation.parse(file('REQUEST', event())),
          Response.tentative,
          'me@other.example',
        );
        final attendees = copy().all('ATTENDEE').toList();
        expect(attendees, hasLength(2));
        expect(attendees.last.value, 'mailto:me@other.example');
        expect(attendees.last.params['PARTSTAT'], 'TENTATIVE');
        expect(attendees.last.params['SCHEDULE-AGENT'], 'NONE');
      });

      test('an update keeps the answer when the time stays', () async {
        final icloud = dav.provider();
        await icloud.saveCopy(
          _home,
          ReceivedInvitation.parse(file('REQUEST', event())),
          Response.accepted,
          'me@work.example',
        );
        await icloud.updateCopy(
          copyId,
          ReceivedInvitation.parse(
            file('REQUEST', [...event(sequence: 1), 'LOCATION:Room 9']),
          ),
        );
        expect(dav.last('PUT').headers['if-match'], '"c1"');
        expect(copy().text('LOCATION'), 'Room 9');
        expect(copy().text('SEQUENCE'), '1');
        expect(copy().property('ATTENDEE')!.params['PARTSTAT'], 'ACCEPTED');
        expect(copy().property('ATTENDEE')!.params['SCHEDULE-AGENT'], 'NONE');
        expect(copy().property('ORGANIZER')!.params['SCHEDULE-AGENT'], 'NONE');
      });

      test('an update that moves the time asks for an answer again', () async {
        final icloud = dav.provider();
        await icloud.saveCopy(
          _home,
          ReceivedInvitation.parse(file('REQUEST', event())),
          Response.accepted,
          'me@work.example',
        );
        await icloud.updateCopy(
          copyId,
          ReceivedInvitation.parse(
            file('REQUEST', event(sequence: 1, start: '100000')),
          ),
        );
        expect(copy().property('ATTENDEE')!.params['PARTSTAT'], 'NEEDS-ACTION');
        final moved = await icloud.getEvent(copyId);
        expect(moved.startUtc, DateTime.utc(2026, 12, 10, 16));
        expect(moved.awaitingAnswer, isTrue);
      });

      test('a cancelled occurrence is read on its own', () async {
        final icloud = dav.provider();
        await icloud.saveCopy(
          _home,
          ReceivedInvitation.parse(
            file('REQUEST', [...event(), 'RRULE:FREQ=WEEKLY;COUNT=3']),
          ),
          Response.accepted,
          'me@work.example',
        );
        final one = ReceivedInvitation.parse(
          file('CANCEL', [
            ...event(sequence: 2),
            'RECURRENCE-ID;TZID=UTC:20261217T150000',
            'STATUS:CANCELLED',
          ]),
        );
        await icloud.cancelCopy(copyId, one);
        final occurrence = await icloud.copyEvent(
          copyId,
          occurrence: one.recurrenceId,
        );
        expect(occurrence.startUtc, DateTime.utc(2026, 12, 17, 15));
        expect(occurrence.cancelled, isTrue);
        expect(occurrence.seriesId, copyId);
        expect((await icloud.copyEvent(copyId)).cancelled, isFalse);
      });

      test('a cancellation marks the copy, which is still shown', () async {
        final icloud = dav.provider();
        await icloud.saveCopy(
          _home,
          ReceivedInvitation.parse(file('REQUEST', event())),
          Response.accepted,
          'me@work.example',
        );
        await icloud.cancelCopy(
          copyId,
          ReceivedInvitation.parse(
            file('CANCEL', [...event(sequence: 1), 'STATUS:CANCELLED']),
          ),
        );
        expect(copy().text('STATUS'), 'CANCELLED');
        expect((await icloud.getEvent(copyId)).cancelled, isTrue);
      });
    });

    group('answering an invitation from another iCloud user', () {
      List<String> invitation({String own = '', String organizer = ''}) => [
        'BEGIN:VEVENT',
        'UID:relay@icloud.example',
        'SUMMARY:Family dinner',
        'SEQUENCE:0',
        'DTSTART;TZID=America/Chicago:20261207T110000',
        'DTEND;TZID=America/Chicago:20261207T113000',
        'RRULE:FREQ=WEEKLY;COUNT=4',
        'ATTENDEE;CUTYPE=INDIVIDUAL;PARTSTAT=ACCEPTED;ROLE=CHAIR;'
            'EMAIL=kim@example.com:/2/principal/',
        own.isEmpty
            ? 'ATTENDEE;CN=Me;PARTSTAT=NEEDS-ACTION;RSVP=TRUE;'
                  'EMAIL=$_me$_principalLine'
            : own,
        organizer.isEmpty
            ? 'ORGANIZER;EMAIL=kim@example.com;CN=Kim:/2/principal/'
            : organizer,
        'END:VEVENT',
      ];
      FakeDav holding(List<String> event) => FakeDav(
        withHome({
          'GET ${_home}dinner.ics': (_) =>
              (200, _ics(event), const {'etag': '"d1"'}),
          'PUT ${_home}dinner.ics': (_) => (204, '', const {}),
        }),
      );

      test('it is answered through iCloud, not by mail', () async {
        final event = await holding(
          invitation(),
        ).provider().getEvent('$_homeId/dinner.ics');
        expect(event.isInvitation, isTrue);
        expect(event.awaitingAnswer, isTrue);
        expect(event.canRespond, isTrue);
        expect(event.answerByMail, isFalse);
      });

      test('the answer is written on the user\'s attendee', () async {
        final dav = holding(invitation());
        await dav.provider().respond('$_homeId/dinner.ics', Response.tentative);
        final put = dav.last('PUT');
        expect(put.headers['if-match'], '"d1"');
        final event = IcalComponent.parse(put.body).components.single;
        expect(
          {
            for (final a in event.all('ATTENDEE'))
              icalAddress(a): a.params['PARTSTAT'],
          },
          {'kim@example.com': 'ACCEPTED', _me: 'TENTATIVE'},
        );
        expect(event.text('SEQUENCE'), '0');
      });

      test('one occurrence is answered as an override', () async {
        final dav = holding(invitation());
        await dav.provider().respond(
          '$_homeId/dinner.ics@20261214T170000Z',
          Response.declined,
        );
        final events = IcalComponent.parse(dav.last('PUT').body).components;
        expect(events, hasLength(2));
        expect(events.last.property('RECURRENCE-ID')!.value, '20261214T110000');
        expect(
          [
            for (final e in events)
              for (final a in e.all('ATTENDEE'))
                if (icalAddress(a) == _me) a.params['PARTSTAT'],
          ],
          ['NEEDS-ACTION', 'DECLINED'],
        );
      });

      test('the organizer\'s own copy, in a calendar shared with the user, '
          'is not the user\'s invitation', () async {
        final dav = holding(
          invitation(
            own:
                'ATTENDEE;CN=Me;EMAIL=$_me;PARTSTAT=NEEDS-ACTION;'
                'SCHEDULE-STATUS=1.2:mailto:$_me',
          ),
        );
        final event = await dav.provider().getEvent('$_homeId/dinner.ics');
        expect(event.isInvitation, isFalse);
        expect(event.userIsOrganizer, isFalse);
        await expectLater(
          dav.provider().respond('$_homeId/dinner.ics', Response.accepted),
          throwsA(isA<ProviderException>()),
        );
        expect(dav.requests.where((r) => r.method == 'PUT'), isEmpty);
      });

      test('an invitation from outside iCloud is not answered here', () async {
        final dav = holding(
          invitation(
            organizer: 'ORGANIZER;EMAIL=kim@example.com:mailto:kim@example.com',
          ),
        );
        final event = await dav.provider().getEvent('$_homeId/dinner.ics');
        expect(event.isInvitation, isTrue);
        expect(event.canRespond, isFalse);
        await expectLater(
          dav.provider().respond('$_homeId/dinner.ics', Response.accepted),
          throwsA(isA<ProviderException>()),
        );
        expect(dav.requests.where((r) => r.method == 'PUT'), isEmpty);
      });
    });
  });
}
