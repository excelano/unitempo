// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  CalendarEvent event({
    bool userIsOrganizer = false,
    bool userIsInvited = true,
    Response? userResponse,
    List<Attendee> attendees = const [],
  }) => CalendarEvent(
    providerId: 'e1',
    accountId: 'a1',
    calendarId: 'c1',
    title: 'Sync',
    startUtc: DateTime.utc(2026, 3, 13, 15),
    endUtc: DateTime.utc(2026, 3, 13, 16),
    userIsOrganizer: userIsOrganizer,
    userIsInvited: userIsInvited,
    userResponse: userResponse,
    attendees: attendees,
  );

  test('an invitation without a response awaits an answer', () {
    expect(event().isInvitation, isTrue);
    expect(event().awaitingAnswer, isTrue);
    expect(event(userResponse: Response.tentative).awaitingAnswer, isFalse);
  });

  test('an event the user is not invited to is not an invitation', () {
    final shared = event(userIsInvited: false);
    expect(shared.isInvitation, isFalse);
    expect(shared.awaitingAnswer, isFalse);
    expect(shared.isPlain, isFalse);
  });

  test('an all-day event spans whole UTC days', () {
    final holiday = CalendarEvent(
      providerId: 'h',
      accountId: 'a1',
      calendarId: 'c1',
      title: 'Holiday',
      startUtc: DateTime.utc(2026, 11, 26),
      endUtc: DateTime.utc(2026, 11, 27),
      allDay: true,
      userIsOrganizer: false,
    );
    expect(holiday.allDay, isTrue);
    expect(
      () => CalendarEvent(
        providerId: 'h',
        accountId: 'a1',
        calendarId: 'c1',
        title: 'Holiday',
        startUtc: DateTime.utc(2026, 11, 26, 6),
        endUtc: DateTime.utc(2026, 11, 27),
        allDay: true,
        userIsOrganizer: false,
      ),
      throwsArgumentError,
    );
  });

  test('the user\'s own events are not invitations', () {
    expect(event(userIsOrganizer: true).isInvitation, isFalse);
    expect(event(userIsOrganizer: true).awaitingAnswer, isFalse);
  });

  test('a plain event has no attendees', () {
    expect(event(userIsOrganizer: true).isPlain, isTrue);
    expect(
      event(
        userIsOrganizer: true,
        attendees: [
          const Attendee(
            email: 'a@example.org',
            status: AttendeeStatus.accepted,
          ),
        ],
      ).isPlain,
      isFalse,
    );
  });

  test('times must be UTC and in order', () {
    expect(
      () => CalendarEvent(
        providerId: 'e1',
        accountId: 'a1',
        calendarId: 'c1',
        title: 'Sync',
        startUtc: DateTime(2026, 3, 13, 15),
        endUtc: DateTime.utc(2026, 3, 13, 16),
        userIsOrganizer: true,
      ),
      throwsArgumentError,
    );
    expect(
      () => CalendarEvent(
        providerId: 'e1',
        accountId: 'a1',
        calendarId: 'c1',
        title: 'Sync',
        startUtc: DateTime.utc(2026, 3, 13, 16),
        endUtc: DateTime.utc(2026, 3, 13, 15),
        userIsOrganizer: true,
      ),
      throwsArgumentError,
    );
  });

  test('copyWith replaces only what it is given', () {
    final answered = event().copyWith(userResponse: Response.accepted);
    expect(answered.userResponse, Response.accepted);
    expect(answered.title, 'Sync');
  });

  group('the description', () {
    final start = DateTime.utc(2026, 3, 13, 15);
    const link = 'https://meet.example.com/x';
    const notes = 'Agenda:\n1. Numbers\n\nBring the draft.';
    EventContent content({String? courtesy, String? notes, String? link}) =>
        EventContent(
          title: 'Sync',
          startUtc: start,
          endUtc: start.add(const Duration(hours: 1)),
          courtesyLine: courtesy,
          notes: notes,
          onlineMeetingUrl: link,
        );

    test('written is the courtesy line, the notes, then the link', () {
      expect(content().describe(), isNull);
      expect(
        content(
          courtesy: courtesyLine(start),
          notes: notes,
          link: link,
        ).describe(),
        '${courtesyLine(start)}\n\n$notes\n\n$link',
      );
    });

    test('written holds the link once, and not where the service keeps it', () {
      expect(
        content(notes: 'Join at $link today.', link: link).describe(),
        'Join at $link today.',
      );
      expect(
        content(notes: notes, link: link).describe(serviceLink: link),
        notes,
      );
    });

    test('read, it gives the notes without the courtesy line', () {
      expect(readDescription('${courtesyLine(start)}\n\n$notes'), (
        notes: notes,
        link: null,
      ));
      expect(readDescription(courtesyLine(start)), (notes: null, link: null));
      expect(readDescription(null), (notes: null, link: null));
      expect(readDescription('  \n'), (notes: null, link: null));
    });

    test('read, a link alone at the end is the meeting link', () {
      expect(readDescription('$notes\n\n$link'), (notes: notes, link: link));
      expect(readDescription(link), (notes: null, link: link));
      expect(readDescription('$notes\n\n$link', link: link), (
        notes: notes,
        link: link,
      ));
    });

    test('read, a link the service keeps elsewhere stays in the notes', () {
      expect(
        readDescription('$notes\n\n$link', link: 'https://teams.example.com/y'),
        (notes: '$notes\n\n$link', link: 'https://teams.example.com/y'),
      );
      expect(readDescription('See $link\n\nThanks'), (
        notes: 'See $link\n\nThanks',
        link: null,
      ));
    });

    test('read and written again, it says the same', () {
      final stored = '${courtesyLine(start)}\n\n$notes\n\n$link';
      final read = readDescription(stored);
      expect(
        content(
          courtesy: courtesyLine(start),
          notes: read.notes,
          link: read.link,
        ).describe(),
        stored,
      );
    });

    test('the same text in other spacing is the same description', () {
      expect(sameDescription('A\r\n\r\n\r\nB  \n', 'A\n\nB'), isTrue);
      expect(sameDescription(null, '  '), isTrue);
      expect(sameDescription('A\nB', 'A\n\nB'), isFalse);
      expect(sameDescription('A', null), isFalse);
    });
  });
}
