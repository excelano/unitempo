// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/ui/calendar_label.dart';
import 'package:unitempo/ui/editor/conflicts.dart';
import 'package:unitempo_core/unitempo_core.dart';

CalendarEvent _event(
  String title,
  DateTime start,
  DateTime end, {
  bool allDay = false,
  Response? response,
}) => CalendarEvent(
  providerId: 'p/$title',
  accountId: 'a',
  calendarId: 'c',
  title: title,
  startUtc: start,
  endUtc: end,
  allDay: allDay,
  userIsOrganizer: response == null,
  userIsInvited: response != null,
  userResponse: response,
);

void main() {
  group('conflicts', () {
    final start = DateTime.utc(2026, 12, 2, 16);
    const hour = Duration(hours: 1);

    test(
      'an overlapping timed event conflicts; all-day and declined do not',
      () {
        final events = [
          _event(
            'Overlap',
            start.subtract(const Duration(minutes: 30)),
            start.add(const Duration(minutes: 30)),
          ),
          _event('Adjacent', start.add(hour), start.add(hour * 2)),
          _event(
            'Day 6',
            DateTime.utc(2026, 12, 2),
            DateTime.utc(2026, 12, 3),
            allDay: true,
          ),
          _event(
            'Declined',
            start,
            start.add(hour),
            response: Response.declined,
          ),
        ];
        expect(
          [
            for (final e in conflictsWith(events, [start], hour)) e.title,
          ],
          ['Overlap'],
        );
      },
    );

    test('the event being edited does not conflict with itself', () {
      final self = _event('Self', start, start.add(hour));
      expect(
        conflictsWith([self], [start], hour, editingId: self.providerId),
        isEmpty,
      );
    });
  });

  group('calendar label', () {
    final work = Calendar(
      id: 'w',
      accountId: 'me@contoso.com',
      name: 'Calendar',
      writable: true,
    );
    final gmail = Calendar(
      id: 'g',
      accountId: 'me@gmail.com',
      name: 'me@gmail.com',
      writable: true,
    );

    test('with one account, the name alone', () {
      expect(calendarLabel(work, manyAccounts: false), 'Calendar');
    });

    test('with several, the account beside a name that does not show it', () {
      expect(
        calendarLabel(work, manyAccounts: true),
        'Calendar · me@contoso.com',
      );
      expect(calendarLabel(gmail, manyAccounts: true), 'me@gmail.com');
    });

    test('a subscribed calendar is named by the host of its feed, which '
        'keeps a private address off the screen', () {
      const feed = 'https://calendar.example.org/ical/private-3f9a2c/basic.ics';
      expect(
        calendarLabel(
          Calendar(
            id: feed,
            accountId: feed,
            name: 'Holidays',
            writable: false,
          ),
          manyAccounts: true,
        ),
        'Holidays · calendar.example.org',
      );
      expect(accountLabel(feed), 'calendar.example.org');
      expect(accountLabel('me@gmail.com'), 'me@gmail.com');
    });
  });
}
