// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../../app.dart';
import '../days.dart';
import '../calendar_colors.dart';

const _shownPerDay = 3;
const _entryText = TextStyle(fontSize: 11);
const _entryGap = 2.0;

/// Six weeks of days, from the first day of the week, around the month of
/// [month].
class MonthView extends StatelessWidget {
  const MonthView({
    super.key,
    required this.month,
    required this.events,
    required this.onDay,
    required this.onEvent,
  });

  /// The first of the month.
  final DateTime month;
  final List<CalendarEvent> events;
  final ValueChanged<DateTime> onDay;
  final ValueChanged<CalendarEvent> onEvent;

  static DateTime firstShown(DateTime month, int firstWeekday) =>
      weekStartOf(month, firstWeekday);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = context.timeLocale;
    final firstWeekday = context.firstWeekday;
    final first = firstShown(month, firstWeekday);
    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    locale.shortWeekday((firstWeekday - 1 + i) % 7 + 1),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelMedium,
                  ),
                ),
              ),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: Column(
            children: [
              for (var week = 0; week < 6; week++)
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var d = 0; d < 7; d++)
                        Expanded(
                          child: _DayCell(
                            day: addDays(first, week * 7 + d),
                            inMonth:
                                addDays(first, week * 7 + d).month ==
                                month.month,
                            events: events,
                            onDay: onDay,
                            onEvent: onEvent,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.inMonth,
    required this.events,
    required this.onDay,
    required this.onEvent,
  });

  final DateTime day;
  final bool inMonth;
  final List<CalendarEvent> events;
  final ValueChanged<DateTime> onDay;
  final ValueChanged<CalendarEvent> onEvent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final frame = context.dayFrame;
    final isToday = day == frame.dayOf(AppScope.of(context).nowUtc());
    final (start, end) = (frame.start(day), frame.end(day));
    final next = addDays(day, 1);
    final dayEvents = [
      for (final e in events)
        if (e.allDay
            ? e.startUtc.isBefore(next) && e.endUtc.isAfter(day)
            : e.startUtc.isBefore(end) && e.endUtc.isAfter(start))
          e,
    ];
    final moreStyle = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return InkWell(
      onTap: () => onDay(day),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(color: theme.dividerColor, width: 0.5),
            bottom: BorderSide(color: theme.dividerColor, width: 0.5),
          ),
          color: inMonth ? null : scheme.surfaceContainerLow,
        ),
        padding: const EdgeInsets.all(4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: isToday
                  ? BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(10),
                    )
                  : null,
              child: Text(
                '${day.day}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: isToday
                      ? scheme.onPrimary
                      : inMonth
                      ? null
                      : scheme.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final room = constraints.maxHeight;
                  final entry =
                      _entryGap + _textHeight(context, ' ', _entryText);
                  final all =
                      dayEvents.length <= _shownPerDay &&
                      dayEvents.length * entry <= room;
                  final moreHeight = all
                      ? 0.0
                      : _textHeight(
                          context,
                          context.l10n.moreEvents(dayEvents.length),
                          moreStyle,
                          width: constraints.maxWidth,
                        );
                  final shown = all
                      ? dayEvents.length
                      : min(_shownPerDay, max(0, (room - moreHeight) ~/ entry));
                  final more = dayEvents.length - shown;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final e in dayEvents.take(shown))
                        _MonthEntry(e, onEvent: onEvent),
                      if (more > 0 && moreHeight <= room)
                        Text(context.l10n.moreEvents(more), style: moreStyle),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

double _textHeight(
  BuildContext context,
  String text,
  TextStyle? style, {
  double width = double.infinity,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: Directionality.of(context),
  )..layout(maxWidth: width);
  final height = painter.height;
  painter.dispose();
  return height;
}

class _MonthEntry extends StatelessWidget {
  const _MonthEntry(this.event, {required this.onEvent});

  final CalendarEvent event;
  final ValueChanged<CalendarEvent> onEvent;

  @override
  Widget build(BuildContext context) {
    final (fill, ink) = calendarColors(
      context,
      event.accountId,
      event.calendarId,
    );
    final declined = event.userResponse == Response.declined;
    return InkWell(
      onTap: () => onEvent(event),
      child: Padding(
        padding: const EdgeInsets.only(top: _entryGap),
        child: Row(
          children: [
            Icon(
              event.awaitingAnswer ? Icons.mail_outline : Icons.circle,
              size: event.awaitingAnswer ? 11 : 8,
              color: ink.withValues(alpha: 0.8),
            ),
            const SizedBox(width: 3),
            Expanded(
              child: Text(
                event.allDay
                    ? event.title
                    : '${formatClock(event.startUtc)} ${event.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _entryText.copyWith(
                  decoration: declined ? TextDecoration.lineThrough : null,
                  backgroundColor: fill.withValues(alpha: 0.35),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
