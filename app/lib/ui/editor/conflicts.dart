// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:unitempo_core/unitempo_core.dart';

/// The events that overlap an occurrence starting at any of [starts] and
/// lasting [length]. All-day events mark a day rather than take its time,
/// and declined invitations are not attended, so neither conflicts.
List<CalendarEvent> conflictsWith(
  List<CalendarEvent> events,
  List<DateTime> starts,
  Duration length, {
  String? editingId,
}) => [
  for (final e in events)
    if (!e.allDay &&
        e.providerId != editingId &&
        e.userResponse != Response.declined &&
        starts.any(
          (s) => e.startUtc.isBefore(s.add(length)) && e.endUtc.isAfter(s),
        ))
      e,
];
