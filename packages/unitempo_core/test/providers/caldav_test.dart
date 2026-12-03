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
/// calendar home under the user, and no scheduling unless [schedules]. It
/// names itself [product] in the Server header.
class FakeServer {
  FakeServer({this.schedules = false, this.product});

  final bool schedules;
  final String? product;

  /// Refuses the next DELETE.
  var failDelete = false;
  final requests = <http.Request>[];
  final stored = <String, String>{};

  late final client = MockClient((r) async {
    final response = _respond(r);
    return http.Response(
      response.body,
      response.statusCode,
      headers: {...response.headers, 'server': ?product},
    );
  });

  http.Response _respond(http.Request r) {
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
      _ when r.method == 'DELETE' && failDelete => () {
        failDelete = false;
        return http.Response('', 503);
      }(),
      _ when r.method == 'DELETE' && stored.containsKey(r.url.path) => () {
        stored.remove(r.url.path);
        return http.Response('', 204);
      }(),
      _ when r.method == 'GET' && stored.containsKey(r.url.path) =>
        http.Response(stored[r.url.path]!, 200, headers: {'etag': '"n1"'}),
      _ => http.Response('', 404),
    };
  }

  CalDavCalendarProvider provider({
    MailOutbox? outbox,
    bool? mailCancellations,
  }) => CalDavCalendarProvider(
    accountId: 'me',
    password: 'secret',
    server: Uri.parse('http://dav.example.org/'),
    httpClient: client,
    newUid: () => 'new-uid',
    now: () => DateTime.utc(2026, 11, 24, 12),
    outbox: outbox,
    mailCancellations: mailCancellations,
  );
}

/// Sends from the addresses it is given, keeping what it sent.
class FakeOutbox implements MailOutbox {
  FakeOutbox(this.addresses, {this.fails = false, this.failOnceTo});

  final List<String> addresses;
  final bool fails;

  /// Refuses the first message to this address.
  String? failOnceTo;
  final sent = <MailMessage>[];

  @override
  TimeLocale get locale => TimeLocale.en;

  @override
  bool sendsFrom(String address) => addresses.contains(address);

  @override
  Future<void> send(MailMessage message) async {
    if (fails) throw const MailException(554, 'refused');
    if (message.to == failOnceTo) {
      failOnceTo = null;
      throw const MailException(451, 'try again later');
    }
    sent.add(message);
  }
}

const _weekly =
    'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:weekly\r\n'
    'SUMMARY:Standup\r\nDTSTART;TZID=Europe/Berlin:20261012T090000\r\n'
    'DTEND;TZID=Europe/Berlin:20261012T091500\r\n'
    'RRULE:FREQ=WEEKLY;COUNT=4\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';

const _meeting =
    'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:plan-1\r\n'
    'SEQUENCE:2\r\nSUMMARY:Plan\r\nDTSTART:20261203T170000Z\r\n'
    'DTEND:20261203T173000Z\r\nORGANIZER:mailto:me@example.org\r\n'
    'ATTENDEE;PARTSTAT=ACCEPTED;ROLE=CHAIR:mailto:me@example.org\r\n'
    'ATTENDEE;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:mailto:ann@example.com\r\n'
    'ATTENDEE;PARTSTAT=ACCEPTED:mailto:bob@example.com\r\n'
    'END:VEVENT\r\nEND:VCALENDAR\r\n';

const _meetingPath = '/dav/me/work/plan-1.ics';
final _meetingId = '${Uri.encodeComponent('/dav/me/work/')}/plan-1.ics';

void main() {
  group('addEvent', () {
    Future<IcalComponent> added(List<String> vevent) async {
      final server = FakeServer();
      final caldav = server.provider();
      final events = ReceivedInvitation.eventsOf(
        [
          'BEGIN:VCALENDAR',
          'VERSION:2.0',
          'BEGIN:VEVENT',
          ...vevent,
          'END:VEVENT',
          'END:VCALENDAR',
          '',
        ].join('\r\n'),
      );
      final calendar = (await caldav.listCalendars()).single;
      await caldav.addEvent(calendar.id, events.single);
      final put = server.requests.lastWhere((r) => r.method == 'PUT');
      return IcalComponent.parse(
        put.body,
      ).components.firstWhere((c) => c.name == 'VEVENT');
    }

    test('marks an attendee folded across lines and one with a quoted '
        'name', () async {
      final vevent = await added([
        'UID:slot-2@example.com',
        'DTSTART:20261204T150000Z',
        'DTEND:20261204T160000Z',
        'ATTENDEE;CN=Ann;',
        ' PARTSTAT=ACCEPTED:mailto:ann@example.com',
        'ATTENDEE;CN="Doe, Bob":mailto:bob@example.com',
      ]);
      final attendees = vevent.all('ATTENDEE').toList();
      expect(attendees, hasLength(2));
      for (final a in attendees) {
        expect(a.params['SCHEDULE-AGENT'], 'NONE');
      }
      expect(attendees.first.params['PARTSTAT'], 'ACCEPTED');
      expect(attendees.last.params['CN'], 'Doe, Bob');
    });

    test('writes no DURATION for an all-day event', () async {
      final vevent = await added([
        'UID:day@example.com',
        'DTSTART;VALUE=DATE:20261204',
        'DTEND;VALUE=DATE:20261205',
      ]);
      expect(vevent.property('DURATION'), isNull);
      expect(vevent.property('DTEND')!.value, '20261205');
    });

    test('names an event with no UID by the one it was given', () async {
      final server = FakeServer();
      final caldav = server.provider();
      final event = ReceivedInvitation.eventsOf(
        'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nSUMMARY:No id\r\n'
        'DTSTART:20261204T150000Z\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n',
      ).single;
      final calendar = (await caldav.listCalendars()).single;
      await caldav.addEvent(calendar.id, event);
      final put = server.requests.lastWhere((r) => r.method == 'PUT');
      expect(put.body, contains('UID:${event.uid}'));
      expect(put.url.path, endsWith(Uri.encodeComponent('${event.uid}.ics')));
    });
  });

  test('addEvent writes the file without scheduling anyone', () async {
    final server = FakeServer(schedules: true);
    final caldav = server.provider();
    final events = ReceivedInvitation.eventsOf(
      [
        'BEGIN:VCALENDAR',
        'VERSION:2.0',
        'METHOD:PUBLISH',
        'BEGIN:VEVENT',
        'UID:slot-1@example.com',
        'SUMMARY:Volunteer shift',
        'DTSTART:20261204T150000Z',
        'ORGANIZER;SCHEDULE-AGENT=SERVER;CN=Desk:mailto:desk@example.com',
        'ATTENDEE;RSVP=TRUE:mailto:ann@example.com',
        'END:VEVENT',
        'END:VCALENDAR',
        '',
      ].join('\r\n'),
    );
    final calendar = (await caldav.listCalendars()).single;
    await caldav.addEvent(calendar.id, events.single);
    final put = server.requests.lastWhere((r) => r.method == 'PUT');
    expect(put.url.path, '/dav/me/work/slot-1%40example.com.ics');
    expect(put.headers['if-none-match'], '*');
    expect(put.headers.containsKey('if-match'), isFalse);
    final saved = IcalComponent.parse(put.body);
    final vevent = saved.components.firstWhere((c) => c.name == 'VEVENT');
    expect(saved.property('METHOD'), isNull);
    expect(vevent.property('ORGANIZER')!.params['SCHEDULE-AGENT'], 'NONE');
    expect(vevent.property('ORGANIZER')!.params['CN'], 'Desk');
    final attendee = vevent.property('ATTENDEE')!;
    expect(attendee.params['SCHEDULE-AGENT'], 'NONE');
    expect(attendee.params['RSVP'], 'TRUE');
    expect(vevent.text('SUMMARY'), 'Volunteer shift');
    expect(vevent.property('DURATION')!.value, 'PT1H');
    expect(vevent.property('DTEND'), isNull);
  });

  test('found through .well-known, its calendars in the home', () async {
    final server = FakeServer();
    final calendars = await server.provider().listCalendars();
    expect(
      [for (final c in calendars) (c.id, c.name, c.writable)],
      [('/dav/me/work/', 'Work', true)],
    );
    expect(server.requests.first.url.path, '/.well-known/caldav');
  });

  test('events reuse the calendar list until the calendars are listed '
      'again', () async {
    final server = FakeServer();
    final dav = server.provider();
    final (from, to) = (DateTime.utc(2026, 10, 1), DateTime.utc(2026, 11, 1));
    int listReads() => server.requests
        .where(
          (r) =>
              r.method == 'PROPFIND' &&
              r.url.path == '/dav/me/' &&
              r.headers['depth'] == '1',
        )
        .length;
    await dav.listEvents(from, to);
    await dav.listEvents(from, to);
    expect(listReads(), 1);
    await dav.listCalendars();
    await dav.listEvents(from, to);
    expect(listReads(), 2);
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

  test('an event carries its UID, SEQUENCE and the occurrence it is, '
      'which answers by mail are matched by', () async {
    final server = FakeServer(schedules: true);
    server.stored[_meetingPath] = _meeting;
    final caldav = server.provider();
    final meeting = await caldav.getEvent(_meetingId);
    expect(
      (meeting.uid, meeting.sequence, meeting.recurrenceId),
      ('plan-1', 2, null),
    );
    final first = (await caldav.listEvents(
      DateTime.utc(2026, 10, 1),
      DateTime.utc(2026, 11, 1),
    )).first;
    expect(
      (first.uid, first.sequence, first.recurrenceId),
      ('weekly', 0, DateTime.utc(2026, 10, 12, 7)),
    );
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

  test('cPanel, which mails a series as one meeting, takes no series with '
      'attendees', () async {
    final server = FakeServer(schedules: true, product: 'cPanel');
    final caldav = server.provider();
    final calendar = (await caldav.listCalendars()).single;
    expect((calendar.canInvite, calendar.canInviteToSeries), (true, false));
    final weekly = UtcRecurrence(
      frequency: RecurrenceFrequency.weekly,
      weekdays: {DateTime.tuesday},
      count: 3,
    );
    final content = EventContent(
      title: 'Plan',
      startUtc: DateTime.utc(2026, 12, 1, 15),
      endUtc: DateTime.utc(2026, 12, 1, 16),
      attendeeEmails: ['someone@example.com'],
    );
    await expectLater(
      caldav.createEvent(
        NewEvent(calendarId: calendar.id, content: content, recurrence: weekly),
      ),
      throwsA(isA<ProviderException>()),
    );
    expect(server.stored, isEmpty);
    await caldav.createEvent(
      NewEvent(calendarId: calendar.id, content: content),
    );
    expect(server.stored, hasLength(1));
    final other = (await FakeServer(
      schedules: true,
    ).provider().listCalendars()).single;
    expect(other.canInviteToSeries, isTrue);
  });

  test('a server that schedules takes invitations', () async {
    final calendar = (await FakeServer(
      schedules: true,
    ).provider().listCalendars()).single;
    expect(calendar.canInvite, isTrue);
  });

  test('an edit raises the SEQUENCE only when the time changes, so answers '
      'given before a new title still count', () async {
    final server = FakeServer(schedules: true);
    server.stored[_meetingPath] = _meeting;
    final caldav = server.provider();
    String sequence() => IcalComponent.parse(
      server.stored[_meetingPath]!,
    ).components.single.text('SEQUENCE')!;
    EventContent plan(String title, int hour) => EventContent(
      title: title,
      startUtc: DateTime.utc(2026, 12, 3, hour),
      endUtc: DateTime.utc(2026, 12, 3, hour, 30),
      notes: 'Bring the numbers',
      attendeeEmails: ['ann@example.com', 'bob@example.com'],
    );
    await caldav.updateEvent(_meetingId, plan('Plan, renamed', 17));
    expect(sequence(), '2');
    await caldav.updateEvent(_meetingId, plan('Plan, renamed', 18));
    expect(sequence(), '3');
  });

  group('the description', () {
    const stored =
        'DESCRIPTION:Agenda:\\n1. Numbers\\n\\n\\nBring the draft.'
        '\\n\\nhttps://meet.example.com/x\r\n';
    FakeServer server() => FakeServer(schedules: true)
      ..stored[_meetingPath] = _meeting.replaceFirst(
        'SUMMARY:Plan\r\n',
        'SUMMARY:Plan\r\n$stored',
      );
    EventContent content({String? notes, String? link}) => EventContent(
      title: 'Plan, renamed',
      startUtc: DateTime.utc(2026, 12, 3, 17),
      endUtc: DateTime.utc(2026, 12, 3, 17, 30),
      attendeeEmails: ['ann@example.com', 'bob@example.com'],
      notes: notes,
      onlineMeetingUrl: link,
    );

    test('gives the notes and the meeting link at its end', () async {
      final meeting = await server().provider().getEvent(_meetingId);
      expect(meeting.notes, 'Agenda:\n1. Numbers\n\nBring the draft.');
      expect(meeting.onlineMeetingUrl, 'https://meet.example.com/x');
    });

    test('stays as written when an edit reads the same', () async {
      final dav = server();
      await dav.provider().updateEvent(
        _meetingId,
        content(
          notes: 'Agenda:\n1. Numbers\n\nBring the draft.',
          link: 'https://meet.example.com/x',
        ),
      );
      expect(
        IcalComponent.parse(
          dav.stored[_meetingPath]!,
        ).components.single.text('DESCRIPTION'),
        'Agenda:\n1. Numbers\n\n\nBring the draft.\n\nhttps://meet.example.com/x',
      );
    });

    test('is written again when the notes change', () async {
      final dav = server();
      await dav.provider().updateEvent(_meetingId, content(notes: 'Agenda'));
      expect(
        IcalComponent.parse(
          dav.stored[_meetingPath]!,
        ).components.single.text('DESCRIPTION'),
        'Agenda',
      );
    });
  });

  group('a meeting cancelled on cPanel, which schedules but sends no '
      'cancellations', () {
    FakeServer cpanel() => FakeServer(schedules: true, product: 'cPanel');

    test('is cancelled by mail to each attendee from the organizer\'s '
        'address, then removed', () async {
      final server = cpanel();
      server.stored[_meetingPath] = _meeting;
      final outbox = FakeOutbox(['me@example.org']);
      await server.provider(outbox: outbox).cancelEvent(_meetingId);
      expect(
        [for (final m in outbox.sent) m.to],
        ['ann@example.com', 'bob@example.com'],
      );
      expect({for (final m in outbox.sent) m.from}, {'me@example.org'});
      expect({for (final m in outbox.sent) m.calendarMethod}, {'CANCEL'});
      final event = IcalComponent.parse(
        outbox.sent.first.calendar!,
      ).components.single;
      expect(event.text('UID'), 'plan-1');
      expect(event.text('SEQUENCE'), '3');
      expect(server.stored, isEmpty);
    });

    test('with no mail account for its organizer, is only removed', () async {
      final server = cpanel();
      server.stored[_meetingPath] = _meeting;
      final outbox = FakeOutbox(['other@example.org']);
      await server.provider(outbox: outbox).cancelEvent(_meetingId);
      expect(outbox.sent, isEmpty);
      expect(server.stored, isEmpty);
    });

    test('stays when the cancellation cannot be sent', () async {
      final server = cpanel();
      server.stored[_meetingPath] = _meeting;
      await expectLater(
        server
            .provider(outbox: FakeOutbox(['me@example.org'], fails: true))
            .cancelEvent(_meetingId),
        throwsA(isA<MailException>()),
      );
      expect(server.stored, contains(_meetingPath));
    });

    test('when a send fails, the retry mails only the attendees not yet '
        'cancelled', () async {
      final server = cpanel();
      server.stored[_meetingPath] = _meeting;
      final outbox = FakeOutbox([
        'me@example.org',
      ], failOnceTo: 'bob@example.com');
      final caldav = server.provider(outbox: outbox);
      await expectLater(
        caldav.cancelEvent(_meetingId),
        throwsA(isA<MailException>()),
      );
      expect(server.stored, contains(_meetingPath));
      await caldav.cancelEvent(_meetingId);
      expect(
        [for (final m in outbox.sent) m.to],
        ['ann@example.com', 'bob@example.com'],
      );
      expect(server.stored, isEmpty);
    });

    test('when the removal fails, the retry mails no one again', () async {
      final server = cpanel()..failDelete = true;
      server.stored[_meetingPath] = _meeting;
      final outbox = FakeOutbox(['me@example.org']);
      final caldav = server.provider(outbox: outbox);
      await expectLater(
        caldav.cancelEvent(_meetingId),
        throwsA(isA<ProviderException>()),
      );
      await caldav.cancelEvent(_meetingId);
      expect(outbox.sent, hasLength(2));
      expect(server.stored, isEmpty);
    });

    test('mails the attendees the preview shows, once each', () async {
      final server = cpanel();
      server.stored[_meetingPath] = _meeting.replaceFirst(
        'END:VEVENT',
        'ATTENDEE;PARTSTAT=ACCEPTED:mailto:Ann@Example.com\r\n'
            'ATTENDEE;CUTYPE=ROOM;PARTSTAT=ACCEPTED:mailto:room4@example.org\r\n'
            'ATTENDEE;CUTYPE=RESOURCE:mailto:projector@example.org\r\n'
            'ATTENDEE:urn:uuid:0b6f2c1e-6a7e-4f3f-9a3a-1c2d3e4f5a6b\r\n'
            'END:VEVENT',
      );
      final caldav = server.provider();
      final shown = await caldav.getEvent(_meetingId);
      final outbox = FakeOutbox(['me@example.org']);
      await server.provider(outbox: outbox).cancelEvent(_meetingId);
      expect(
        [for (final m in outbox.sent) m.to],
        [for (final a in shown.attendees) a.email],
      );
      expect(
        [for (final m in outbox.sent) m.to],
        ['ann@example.com', 'bob@example.com'],
      );
    });

    test('sends nothing for an event without attendees', () async {
      final server = cpanel();
      server.stored['/dav/me/work/lunch.ics'] = _meeting.replaceAll(
        RegExp(r'(ORGANIZER|ATTENDEE)[^\r]*\r\n'),
        '',
      );
      final outbox = FakeOutbox(['me@example.org']);
      await server
          .provider(outbox: outbox)
          .cancelEvent('${Uri.encodeComponent('/dav/me/work/')}/lunch.ics');
      expect(outbox.sent, isEmpty);
      expect(server.stored, isEmpty);
    });
  });

  group('whether a cancelled meeting is mailed', () {
    Future<List<MailMessage>> cancelled(
      FakeServer server, {
      bool? mailCancellations,
    }) async {
      server.stored[_meetingPath] = _meeting;
      final outbox = FakeOutbox(['me@example.org']);
      final caldav = server.provider(
        outbox: outbox,
        mailCancellations: mailCancellations,
      );
      await caldav.cancelEvent(_meetingId);
      expect(server.stored, isEmpty);
      return outbox.sent;
    }

    test('a server that sends its own cancellations gets none by mail, so '
        'attendees get one', () async {
      final server = FakeServer(schedules: true, product: 'Apache');
      expect(await server.provider().mailsCancellations(), isFalse);
      expect(await cancelled(server), isEmpty);
    });

    test('cPanel is known by its Server header', () async {
      final server = FakeServer(schedules: true, product: 'cPanel');
      expect(await server.provider().mailsCancellations(), isTrue);
    });

    test('the user\'s choice comes before the server\'s', () async {
      expect(
        await cancelled(
          FakeServer(schedules: true, product: 'cPanel'),
          mailCancellations: false,
        ),
        isEmpty,
      );
      expect(
        await cancelled(FakeServer(schedules: true), mailCancellations: true),
        hasLength(2),
      );
    });
  });
}
