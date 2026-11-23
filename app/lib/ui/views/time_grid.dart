// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../../app.dart';
import '../days.dart';
import 'event_block.dart';

const _hourHeight = 60.0;
const _utcGutter = 52.0;
const _localGutter = 72.0;
const _slotMinutes = 30;

/// The day and week views: UTC days side by side on a UTC hour scale, with
/// the device's local time beside it as a guide.
class TimeGrid extends StatefulWidget {
  const TimeGrid({
    super.key,
    required this.days,
    required this.events,
    required this.onSlot,
    required this.onEvent,
    required this.onDay,
  });

  /// 00:00 UTC of each day shown.
  final List<DateTime> days;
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
    final today = utcDay(scope.nowUtc());
    final locale = context.timeLocale;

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
                        widget.days.first.add(const Duration(hours: 12)),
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
              height: 24 * _hourHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _UtcScale(),
                  if (context.showLocalTime)
                    _LocalScale(day: widget.days.first, zone: scope.deviceZone),
                  for (final day in widget.days)
                    Expanded(
                      child: _DayColumn(
                        day: day,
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
}

class _UtcScale extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium;
    return SizedBox(
      width: _utcGutter,
      child: Column(
        children: [
          for (var h = 0; h < 24; h++)
            SizedBox(
              height: _hourHeight,
              child: Align(
                alignment: Alignment.topCenter,
                child: Text('${h.toString().padLeft(2, '0')}:00', style: style),
              ),
            ),
        ],
      ),
    );
  }
}

/// The local wall clock at each UTC hour of [day], with the day flag where
/// the local date is not the UTC date.
class _LocalScale extends StatelessWidget {
  const _LocalScale({required this.day, required this.zone});

  final DateTime day;
  final String zone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Container(
      width: _localGutter,
      color: theme.colorScheme.surfaceContainerLow,
      child: Column(
        children: [
          for (var h = 0; h < 24; h++)
            SizedBox(
              height: _hourHeight,
              child: Align(
                alignment: Alignment.topCenter,
                child: Text(_label(day.add(Duration(hours: h))), style: style),
              ),
            ),
        ],
      ),
    );
  }

  String _label(DateTime instant) {
    final local = localTime(instant, zone);
    final clock =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    final flag = formatDayOffset(local.dayOffset);
    return flag.isEmpty ? clock : '$clock $flag';
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.day,
    required this.now,
    required this.events,
    required this.onSlot,
    required this.onEvent,
  });

  final DateTime day, now;
  final List<CalendarEvent> events;
  final ValueChanged<DateTime> onSlot;
  final ValueChanged<CalendarEvent> onEvent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final placed = layoutDay(events, day);
    final nowMinutes = now.difference(day).inMinutes;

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
                  onSlot(day.add(Duration(minutes: minutes)));
                },
                child: CustomPaint(
                  painter: _HourLines(
                    line: theme.dividerColor,
                    halfLine: theme.dividerColor.withValues(alpha: 0.35),
                  ),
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
            if (nowMinutes >= 0 && nowMinutes < 24 * 60)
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
  _HourLines({required this.line, required this.halfLine});

  final Color line, halfLine;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Paint()..color = line;
    final half = Paint()..color = halfLine;
    for (var h = 0; h < 24; h++) {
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
      old.line != line || old.halfLine != halfLine;
}

class PlacedEvent {
  PlacedEvent(this.event, this.startMinutes, this.lengthMinutes, this.column);

  final CalendarEvent event;
  final int startMinutes, lengthMinutes, column;

  /// Columns in this event's cluster of overlapping events.
  int columns = 1;
}

/// The part of each event that falls on UTC [day], in side-by-side columns
/// where events overlap.
List<PlacedEvent> layoutDay(List<CalendarEvent> events, DateTime day) {
  const dayMinutes = 24 * 60;
  final segments = [
    for (final e in events)
      if (!e.allDay &&
          e.startUtc.isBefore(day.add(const Duration(days: 1))) &&
          e.endUtc.isAfter(day))
        (
          e,
          max(0, e.startUtc.difference(day).inMinutes),
          min(dayMinutes, e.endUtc.difference(day).inMinutes),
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
