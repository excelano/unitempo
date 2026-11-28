// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/ui/views/time_grid.dart';
import 'package:unitempo_core/unitempo_core.dart';

CalendarEvent _event(String id, DateTime start, int minutes) => CalendarEvent(
  providerId: id,
  accountId: 'a',
  calendarId: 'c',
  title: id,
  startUtc: start,
  endUtc: start.add(Duration(minutes: minutes)),
  userIsOrganizer: true,
);

void main() {
  final day = DateTime.utc(2026, 3, 13);

  test('overlapping events share a cluster, separate ones do not', () {
    final placed = layoutDay(
      [
        _event('a', day.add(const Duration(hours: 7)), 120),
        _event('b', day.add(const Duration(hours: 8)), 60),
        _event('c', day.add(const Duration(hours: 12)), 60),
      ],
      day,
      day.add(const Duration(days: 1)),
    );
    final byId = {for (final p in placed) p.event.providerId: p};
    expect((byId['a']!.column, byId['a']!.columns), (0, 2));
    expect((byId['b']!.column, byId['b']!.columns), (1, 2));
    expect((byId['c']!.column, byId['c']!.columns), (0, 1));
  });

  test('an event across midnight UTC is clipped to each day', () {
    final release = _event('r', day.add(const Duration(hours: 23)), 120);
    final next = day.add(const Duration(days: 1));
    final today = layoutDay([release], day, next).single;
    final tomorrow = layoutDay(
      [release],
      next,
      next.add(const Duration(days: 1)),
    ).single;
    expect((today.startMinutes, today.lengthMinutes), (23 * 60, 60));
    expect((tomorrow.startMinutes, tomorrow.lengthMinutes), (0, 60));
  });

  test('a 23-hour day places events by the minutes since its start', () {
    final placed = layoutDay(
      [_event('late', DateTime.utc(2026, 3, 9, 4), 120)],
      DateTime.utc(2026, 3, 8, 6),
      DateTime.utc(2026, 3, 9, 5),
    ).single;
    expect((placed.startMinutes, placed.lengthMinutes), (22 * 60, 60));
  });

  test('a drag spans the slots it touched, in either direction', () {
    expect(slotSpan(15 * 60 + 10, 16 * 60 + 20, 1440), (900, 990));
    expect(slotSpan(16 * 60 + 20, 15 * 60 + 10, 1440), (900, 990));
    expect(slotSpan(15 * 60 + 10, 15 * 60 + 25, 1440), (900, 930));
  });

  test('a drag stops at the day\'s start and end', () {
    expect(slotSpan(22 * 60 + 40, 2000, 23 * 60), (22 * 60 + 30, 23 * 60));
    expect(slotSpan(30, -45, 1440), (0, 60));
  });
}
