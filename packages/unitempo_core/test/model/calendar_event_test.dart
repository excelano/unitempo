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
}
