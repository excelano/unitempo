// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../../app.dart';
import '../days.dart';
import '../calendar_colors.dart';
import '../event_style.dart';

/// The events ahead, one heading per day that has any.
class AgendaView extends StatelessWidget {
  const AgendaView({
    super.key,
    required this.from,
    required this.events,
    required this.onEvent,
  });

  /// The first day shown; an event already under way is listed under it.
  final DateTime from;
  final List<CalendarEvent> events;
  final ValueChanged<CalendarEvent> onEvent;

  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) return Center(child: Text(context.l10n.agendaEmpty));
    final theme = Theme.of(context);
    final zone = AppScope.of(context).deviceZone;
    final locale = context.timeLocale;
    final frame = context.dayFrame;
    DateTime dayOf(CalendarEvent e) {
      final start = e.allDay ? utcDay(e.startUtc) : frame.dayOf(e.startUtc);
      return start.isBefore(from) ? from : start;
    }

    final listed = [for (final e in events) (day: dayOf(e), event: e)];
    listed.sort(
      (a, b) => a.day != b.day
          ? a.day.compareTo(b.day)
          : a.event.allDay != b.event.allDay
          ? (a.event.allDay ? -1 : 1)
          : a.event.startUtc.compareTo(b.event.startUtc),
    );
    final rows = <Widget>[];
    DateTime? heading;
    for (final (:day, event: e) in listed) {
      if (day != heading) {
        heading = day;
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
            child: Text(
              formatLongDate(day, locale: locale, year: true),
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        );
      }
      final (fill, ink) = calendarColors(context, e.accountId, e.calendarId);
      rows.add(
        ListTile(
          onTap: () => onEvent(e),
          leading: Container(
            width: 64,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: e.awaitingAnswer ? null : fill,
              border: Border.all(color: ink.withValues(alpha: 0.6)),
              borderRadius: BorderRadius.circular(6),
            ),
            child: FittedBox(
              child: Column(
                children: [
                  Text(
                    e.allDay ? context.l10n.allDay : formatClock(e.startUtc),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: e.awaitingAnswer ? null : ink,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (!e.allDay)
                    Text(
                      'UTC',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: e.awaitingAnswer ? null : ink,
                      ),
                    ),
                ],
              ),
            ),
          ),
          title: Text(
            e.title,
            style: e.userResponse == Response.declined
                ? const TextStyle(decoration: TextDecoration.lineThrough)
                : null,
          ),
          subtitle: e.allDay
              ? null
              : Text(
                  '${formatClock(e.startUtc)}–${formatClock(e.endUtc)} UTC'
                  '${context.showLocalTime ? ' · ${localLabel(context, e.startUtc, zone)}' : ''}',
                ),
          trailing: e.isPlain ? null : ResponseBadges(e, size: 14),
        ),
      );
    }
    return ListView(padding: const EdgeInsets.only(bottom: 88), children: rows);
  }
}
