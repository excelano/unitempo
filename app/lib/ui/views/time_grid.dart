// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../../app.dart';
import '../../state/settings.dart';
import '../days.dart';
import 'daylight.dart';
import 'event_block.dart';

const _hourHeight = 60.0;
const _utcGutter = 52.0;
const _localGutter = 72.0;
const _slotMinutes = 30;

/// The day and week views: days side by side on a UTC hour scale, with the
/// device's local time beside it as a guide. A day runs from its start in
/// the app's [DayFrame], and both scales follow the middle day shown.
class TimeGrid extends StatefulWidget {
  const TimeGrid({
    super.key,
    required this.days,
    this.hiddenDays = const [],
    required this.events,
    required this.onSlot,
    required this.onEvent,
    required this.onDay,
  });

  /// The dates shown.
  final List<DateTime> days;

  /// Dates of the week left out, each marked beside the shown days when it
  /// holds events.
  final List<DateTime> hiddenDays;
  final List<CalendarEvent> events;
  final ValueChanged<DateTime> onSlot;
  final ValueChanged<CalendarEvent> onEvent;
  final ValueChanged<DateTime> onDay;

  @override
  State<TimeGrid> createState() => _TimeGridState();
}

class _TimeGridState extends State<TimeGrid> {
  final _scroll = ScrollController(initialScrollOffset: 6 * _hourHeight);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final frame = context.dayFrame;
    final today = frame.dayOf(scope.nowUtc());
    final locale = context.timeLocale;
    final middle = widget.days[widget.days.length ~/ 2];
    final hours = (widget.days.map(frame.minutes).reduce(max) / 60).ceil();
    final daylight = scope.settings.daylight ? scope.settings.place : null;

    return Column(
      children: [
        SizedBox(
          height: 40,
          child: Row(
            children: [
              SizedBox(
                width: _utcGutter,
                child: Center(
                  child: Text('UTC', style: theme.textTheme.labelMedium),
                ),
              ),
              if (context.showLocalTime)
                SizedBox(
                  width: _localGutter,
                  child: Center(
                    child: Text(
                      zoneAbbreviation(
                        scope.deviceZone,
                        frame.start(middle).add(const Duration(hours: 12)),
                      ),
                      style: theme.textTheme.labelSmall?.copyWith(color: muted),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              for (final day in widget.days)
                Expanded(
                  child: InkWell(
                    onTap: () => widget.onDay(day),
                    child: Center(
                      child: Text(
                        '${locale.shortWeekday(day.weekday)}'
                        '${widget.days.length > 1 && context.isPhone ? '\n' : ' '}'
                        '${day.day}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: day == today
                              ? theme.colorScheme.primary
                              : null,
                          fontWeight: day == today ? FontWeight.bold : null,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_hiddenWithEvents(frame) case final hidden when hidden.isNotEmpty)
          _HiddenDays(
            before: [
              for (final h in hidden)
                if (h.$1.isBefore(widget.days.first)) h,
            ],
            after: [
              for (final h in hidden)
                if (h.$1.isAfter(widget.days.last)) h,
            ],
            onDay: widget.onDay,
          ),
        if (widget.events.any((e) => e.allDay))
          _AllDayRow(
            days: widget.days,
            events: [
              for (final e in widget.events)
                if (e.allDay) e,
            ],
            onEvent: widget.onEvent,
          ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            child: SizedBox(
              height: hours * _hourHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Scale(
                    start: frame.start(middle),
                    day: middle,
                    hours: hours,
                    width: _utcGutter,
                  ),
                  if (context.showLocalTime)
                    _Scale(
                      start: frame.start(middle),
                      day: middle,
                      hours: hours,
                      width: _localGutter,
                      zone: scope.deviceZone,
                    ),
                  for (final day in widget.days)
                    Expanded(
                      child: _DayColumn(
                        place: daylight,
                        start: frame.start(day),
                        end: frame.end(day),
                        hours: hours,
                        now: scope.nowUtc(),
                        events: widget.events,
                        onSlot: widget.onSlot,
                        onEvent: widget.onEvent,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The hidden days that hold events, with how many.
  List<(DateTime, int)> _hiddenWithEvents(DayFrame frame) => [
    for (final day in widget.hiddenDays)
      if (_eventsOn(day, frame) case final count when count > 0) (day, count),
  ];

  /// The events on [day]: timed ones within it in [frame], and date-only
  /// ones on its date.
  int _eventsOn(DateTime day, DayFrame frame) => widget.events.where((e) {
    final (start, end) = e.allDay
        ? (day, addDays(day, 1))
        : (frame.start(day), frame.end(day));
    return e.startUtc.isBefore(end) && e.endUtc.isAfter(start);
  }).length;
}

/// A strip under the day names marking the hidden days that hold events:
/// those before the shown days at its start, those after at its end. Each
/// marker opens its day.
class _HiddenDays extends StatelessWidget {
  const _HiddenDays({
    required this.before,
    required this.after,
    required this.onDay,
  });

  final List<(DateTime, int)> before, after;
  final ValueChanged<DateTime> onDay;

  Widget _marker(BuildContext context, (DateTime, int) hidden) {
    final (day, count) = hidden;
    final l = context.l10n;
    final locale = context.timeLocale;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tooltip(
        message: l.hiddenDayEvents(
          count,
          '${locale.shortWeekday(day.weekday)} ${day.day}',
        ),
        child: Material(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => onDay(day),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                l.hiddenDay(locale.shortWeekday(day.weekday), count),
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: _utcGutter + (context.showLocalTime ? _localGutter : 0),
      bottom: 4,
    ),
    child: Row(
      children: [
        for (final h in before) _marker(context, h),
        const Spacer(),
        for (final h in after) _marker(context, h),
      ],
    ),
  );
}

/// The clock at each hour from [start], in [zone] or else in UTC, with the
/// day flag where that clock's date is not [day].
class _Scale extends StatelessWidget {
  const _Scale({
    required this.start,
    required this.day,
    required this.hours,
    required this.width,
    this.zone,
  });

  final DateTime start, day;
  final int hours;
  final double width;
  final String? zone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = zone == null
        ? theme.textTheme.labelMedium
        : theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          );
    return Container(
      width: width,
      color: zone == null ? null : theme.colorScheme.surfaceContainerLow,
      child: Column(
        children: [
          for (var h = 0; h < hours; h++)
            SizedBox(
              height: _hourHeight,
              child: Align(
                alignment: Alignment.topCenter,
                child: Text(
                  _label(start.add(Duration(hours: h))),
                  style: style,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _label(DateTime instant) {
    final (date, hour, minute) = switch (zone) {
      final zone? => () {
        final local = localTime(instant, zone);
        return (
          DateTime.utc(local.year, local.month, local.day),
          local.hour,
          local.minute,
        );
      }(),
      null => (utcDay(instant), instant.hour, instant.minute),
    };
    String two(int n) => n.toString().padLeft(2, '0');
    final flag = formatDayOffset(date.difference(day).inDays);
    return flag.isEmpty
        ? '${two(hour)}:${two(minute)}'
        : '${two(hour)}:${two(minute)} $flag';
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.place,
    required this.start,
    required this.end,
    required this.hours,
    required this.now,
    required this.events,
    required this.onSlot,
    required this.onEvent,
  });

  /// Where the daylight guide shades the day, or null without it.
  final Place? place;

  /// The instants the day begins and ends.
  final DateTime start, end;

  /// The hours the grid is tall, which a shorter day leaves shaded.
  final int hours;
  final DateTime now;
  final List<CalendarEvent> events;
  final ValueChanged<DateTime> onSlot;
  final ValueChanged<CalendarEvent> onEvent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final placed = layoutDay(events, start, end);
    final dayMinutes = end.difference(start).inMinutes;
    final nowMinutes = now.difference(start).inMinutes;

    return LayoutBuilder(
      builder: (context, size) {
        final width = size.maxWidth;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) {
                  final minutes =
                      (details.localPosition.dy / _hourHeight * 60) ~/
                      _slotMinutes *
                      _slotMinutes;
                  if (minutes < dayMinutes) {
                    onSlot(start.add(Duration(minutes: minutes)));
                  }
                },
                child: CustomPaint(
                  painter: switch (place) {
                    final place? => DaylightPainter(
                      marks: daylightMarks(place, start, end, _hourHeight),
                      brightness: theme.brightness,
                    ),
                    null => null,
                  },
                  foregroundPainter: _HourLines(
                    line: theme.dividerColor,
                    halfLine: theme.dividerColor.withValues(alpha: 0.35),
                    hours: hours,
                  ),
                ),
              ),
            ),
            if (dayMinutes < hours * 60)
              Positioned(
                top: dayMinutes / 60 * _hourHeight,
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: ColoredBox(
                    color: theme.colorScheme.surfaceContainerLow,
                  ),
                ),
              ),
            for (final p in placed)
              Positioned(
                top: p.startMinutes / 60 * _hourHeight,
                height: max(p.lengthMinutes, 22) / 60 * _hourHeight - 1,
                left: width * p.column / p.columns + 1,
                width: width / p.columns - 2,
                child: EventBlock(p.event, onTap: () => onEvent(p.event)),
              ),
            if (nowMinutes >= 0 && nowMinutes < dayMinutes)
              Positioned(
                top: nowMinutes / 60 * _hourHeight - 1,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Container(height: 2, color: theme.colorScheme.error),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _HourLines extends CustomPainter {
  _HourLines({required this.line, required this.halfLine, required this.hours});

  final Color line, halfLine;
  final int hours;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Paint()..color = line;
    final half = Paint()..color = halfLine;
    for (var h = 0; h < hours; h++) {
      final y = h * _hourHeight;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), full);
      canvas.drawLine(
        Offset(0, y + _hourHeight / 2),
        Offset(size.width, y + _hourHeight / 2),
        half,
      );
    }
    canvas.drawLine(Offset.zero, Offset(0, size.height), full);
  }

  @override
  bool shouldRepaint(_HourLines old) =>
      old.line != line || old.halfLine != halfLine || old.hours != hours;
}

class PlacedEvent {
  PlacedEvent(this.event, this.startMinutes, this.lengthMinutes, this.column);

  final CalendarEvent event;
  final int startMinutes, lengthMinutes, column;

  /// Columns in this event's cluster of overlapping events.
  int columns = 1;
}

/// The part of each timed event that falls in the day from [start] to
/// [end], in minutes from [start], in side-by-side columns where events
/// overlap.
List<PlacedEvent> layoutDay(
  List<CalendarEvent> events,
  DateTime start,
  DateTime end,
) {
  final dayMinutes = end.difference(start).inMinutes;
  final segments = [
    for (final e in events)
      if (!e.allDay && e.startUtc.isBefore(end) && e.endUtc.isAfter(start))
        (
          e,
          max(0, e.startUtc.difference(start).inMinutes),
          min(dayMinutes, e.endUtc.difference(start).inMinutes),
        ),
  ]..sort((a, b) => a.$2 != b.$2 ? a.$2 - b.$2 : b.$3 - a.$3);

  final placed = <PlacedEvent>[];
  var cluster = <PlacedEvent>[];
  var columnEnds = <int>[];
  var clusterEnd = 0;

  void closeCluster() {
    for (final p in cluster) {
      p.columns = columnEnds.length;
    }
    placed.addAll(cluster);
    cluster = [];
    columnEnds = [];
  }

  for (final (event, start, end) in segments) {
    final drawnEnd = max(end, start + 22);
    if (cluster.isNotEmpty && start >= clusterEnd) closeCluster();
    var column = columnEnds.indexWhere((columnEnd) => columnEnd <= start);
    if (column < 0) {
      column = columnEnds.length;
      columnEnds.add(drawnEnd);
    } else {
      columnEnds[column] = drawnEnd;
    }
    cluster.add(PlacedEvent(event, start, end - start, column));
    clusterEnd = cluster.length == 1 ? drawnEnd : max(clusterEnd, drawnEnd);
  }
  closeCluster();
  return placed;
}

/// Date-only events, on the UTC days their dates name.
class _AllDayRow extends StatelessWidget {
  const _AllDayRow({
    required this.days,
    required this.events,
    required this.onEvent,
  });

  final List<DateTime> days;
  final List<CalendarEvent> events;
  final ValueChanged<CalendarEvent> onEvent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: _utcGutter + (context.showLocalTime ? _localGutter : 0),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Text(
              context.l10n.allDay,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        for (final day in days)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: _AllDayCell(
                day: day,
                events: [
                  for (final e in events)
                    if (e.startUtc.isBefore(day.add(const Duration(days: 1))) &&
                        e.endUtc.isAfter(day))
                      e,
                ],
                onEvent: onEvent,
              ),
            ),
          ),
      ],
    );
  }
}

/// One day's all-day events in at most [_allDayRows] rows: when there are
/// more, the last row says how many more and lists them all.
class _AllDayCell extends StatelessWidget {
  const _AllDayCell({
    required this.day,
    required this.events,
    required this.onEvent,
  });

  final DateTime day;
  final List<CalendarEvent> events;
  final ValueChanged<CalendarEvent> onEvent;

  Widget _row(Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: SizedBox(height: 22, width: double.infinity, child: child),
  );

  Future<void> _showAll(BuildContext context) async {
    final picked = await showDialog<CalendarEvent>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(
          '${context.l10n.allDay} · ${formatLongDate(day, locale: context.timeLocale)}',
        ),
        children: [
          for (final e in events)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(e),
              child: Text(e.title),
            ),
        ],
      ),
    );
    if (picked != null) onEvent(picked);
  }

  @override
  Widget build(BuildContext context) {
    final overflow = events.length > _allDayRows;
    final shown = overflow ? events.take(_allDayRows - 1) : events;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final e in shown) _row(EventBlock(e, onTap: () => onEvent(e))),
        if (overflow)
          _row(
            Material(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => _showAll(context),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      context.l10n.moreEvents(events.length - shown.length),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: scheme.onSurface),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

const _allDayRows = 2;
