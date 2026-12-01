// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../../app.dart';
import '../../state/settings.dart';
import '../days.dart';
import '../text_height.dart';
import 'daylight.dart';
import 'working_hours.dart';
import 'event_block.dart';

const _highestHour = 4 * Settings.standardHourHeight;
const _utcGutter = 52.0;
const _localGutter = 72.0;
const _slotMinutes = 30;

/// A new event's start, and its length when it was dragged out.
typedef SlotChosen = void Function(DateTime start, Duration? length);

/// The day and week views: days side by side on a UTC hour scale, with the
/// device's local time beside it as a guide. A day runs from its start in
/// the app's [DayFrame], and both scales follow the middle day shown.
///
/// Two fingers, a trackpad pinch or Ctrl and the mouse wheel stretch the
/// hours about the time under them, from the whole day on screen to four
/// times their standard height, and the height is kept in [Settings].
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
  final SlotChosen onSlot;
  final ValueChanged<CalendarEvent> onEvent;
  final ValueChanged<DateTime> onDay;

  @override
  State<TimeGrid> createState() => _TimeGridState();
}

class _TimeGridState extends State<TimeGrid> {
  late final _scroll = ScrollController(
    initialScrollOffset: 6 * AppScope.of(context).settings.hourHeight,
  );

  /// The hour height a pinch is drawing, until it ends and is kept.
  double? _zooming;

  /// The pinch under way: the hour height it began with, the hour under
  /// its middle, and how far down the hours that middle is.
  ({double height, double hour, double y})? _pinch;

  /// The touches on the hours, where they are, and how far apart the two
  /// pinching were when the pinch began.
  final _touches = <int, Offset>{};
  var _spread = 0.0;

  void _startPinch(double height, Offset middle) => setState(
    () => _pinch = (
      height: height,
      hour: (_scroll.offset + middle.dy) / height,
      y: middle.dy,
    ),
  );

  /// Draws hours [height] tall within [range], keeping [hour] [y] down
  /// the hours.
  void _zoom(
    double height, {
    required double hour,
    required double y,
    required (double, double) range,
  }) {
    final (lowest, highest) = range;
    final zoomed = clampDouble(height, lowest, highest);
    setState(() => _zooming = zoomed);
    _scroll.jumpTo(max(0, hour * zoomed - y));
  }

  void _endPinch() {
    _pinch = null;
    _keep();
  }

  void _keep() {
    if (_zooming case final height?) {
      _zooming = null;
      AppScope.of(context).settings.hourHeight = height;
    }
  }

  void _touchMoved(PointerEvent event, (double, double) range) {
    if (!_touches.containsKey(event.pointer)) return;
    _touches[event.pointer] = event.localPosition;
    if ((_pinch, _touches.values.take(2).toList())
        case (final pinch?, [final a, final b]) when _spread > 0) {
      _zoom(
        pinch.height * (a - b).distance / _spread,
        hour: pinch.hour,
        y: pinch.y,
        range: range,
      );
    }
  }

  void _touchEnded(PointerEvent event) {
    if (_touches.remove(event.pointer) == null) return;
    if (_pinch != null && _touches.length < 2) setState(_endPinch);
  }

  /// Ctrl and the wheel, or a scale from the platform, zoom about the
  /// pointer, ahead of the scroll the wheel would otherwise make.
  void _signal(
    PointerSignalEvent event,
    double height,
    (double, double) range,
  ) {
    final factor = switch (event) {
      PointerScrollEvent(:final scrollDelta)
          when HardwareKeyboard.instance.isControlPressed =>
        pow(2, -scrollDelta.dy / 200).toDouble(),
      PointerScaleEvent(:final scale) => scale,
      _ => null,
    };
    if (factor == null) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final y = event.localPosition.dy;
      _zoom(
        height * factor,
        hour: y / height,
        y: y - _scroll.offset,
        range: range,
      );
      _keep();
    });
  }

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
    final settings = scope.settings;
    final daylight = settings.daylight ? settings.place : null;
    final workingHours = switch (settings.workingZone) {
      final zone? when settings.workingHours => (
        zone: zone,
        startMinute: settings.workStart,
        endMinute: settings.workEnd,
      ),
      _ => null,
    };

    return Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: muted,
                        ),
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
          child: LayoutBuilder(
            builder: (context, viewport) {
              final range = (
                min(viewport.maxHeight / hours, _highestHour),
                _highestHour,
              );
              final hourHeight = clampDouble(
                _zooming ?? settings.hourHeight,
                range.$1,
                range.$2,
              );
              return Listener(
                onPointerDown: (event) {
                  if (event.kind != PointerDeviceKind.touch &&
                      event.kind != PointerDeviceKind.stylus) {
                    return;
                  }
                  _touches[event.pointer] = event.localPosition;
                  if (_touches.length == 2) {
                    final [a, b] = _touches.values.toList();
                    _spread = (a - b).distance;
                    _startPinch(hourHeight, (a + b) / 2);
                  }
                },
                onPointerMove: (event) => _touchMoved(event, range),
                onPointerUp: _touchEnded,
                onPointerCancel: _touchEnded,
                onPointerPanZoomStart: (event) =>
                    _startPinch(hourHeight, event.localPosition),
                onPointerPanZoomUpdate: (event) {
                  if (_pinch case final pinch?) {
                    _zoom(
                      pinch.height * event.scale,
                      hour: pinch.hour,
                      y: pinch.y,
                      range: range,
                    );
                  }
                },
                onPointerPanZoomEnd: (_) => setState(_endPinch),
                child: SingleChildScrollView(
                  controller: _scroll,
                  physics: _pinch == null
                      ? null
                      : const NeverScrollableScrollPhysics(),
                  child: Listener(
                    onPointerSignal: (event) =>
                        _signal(event, hourHeight, range),
                    child: SizedBox(
                      height: hours * hourHeight,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Scale(
                            start: frame.start(middle),
                            day: middle,
                            hours: hours,
                            hourHeight: hourHeight,
                            width: _utcGutter,
                          ),
                          if (context.showLocalTime)
                            _Scale(
                              start: frame.start(middle),
                              day: middle,
                              hours: hours,
                              hourHeight: hourHeight,
                              width: _localGutter,
                              zone: scope.deviceZone,
                            ),
                          for (final day in widget.days)
                            Expanded(
                              child: _DayColumn(
                                place: daylight,
                                workingHours: workingHours,
                                start: frame.start(day),
                                end: frame.end(day),
                                hours: hours,
                                hourHeight: hourHeight,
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
              );
            },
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
/// day flag where that clock's date is not [day]. Where the hours are too
/// short for their labels, every second, third or sixth hour is labelled.
class _Scale extends StatelessWidget {
  const _Scale({
    required this.start,
    required this.day,
    required this.hours,
    required this.hourHeight,
    required this.width,
    this.zone,
  });

  final DateTime start, day;
  final int hours;
  final double hourHeight, width;
  final String? zone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = zone == null
        ? theme.textTheme.labelMedium
        : theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          );
    final labels = [
      for (var h = 0; h < hours; h++) _label(start.add(Duration(hours: h))),
    ];
    final tallest = labels
        .map((label) => textHeight(context, label, style, width: width))
        .reduce(max);
    final every = [
      1,
      2,
      3,
      6,
    ].firstWhere((step) => step * hourHeight >= tallest, orElse: () => 6);
    return Container(
      width: width,
      color: zone == null ? null : theme.colorScheme.surfaceContainerLow,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var h = 0; h < hours; h += every)
            Positioned(
              top: h * hourHeight,
              left: 0,
              right: 0,
              child: Text(labels[h], style: style, textAlign: TextAlign.center),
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

class _DayColumn extends StatefulWidget {
  const _DayColumn({
    required this.place,
    required this.workingHours,
    required this.start,
    required this.end,
    required this.hours,
    required this.hourHeight,
    required this.now,
    required this.events,
    required this.onSlot,
    required this.onEvent,
  });

  /// Where the daylight guide shades the day, or null without it.
  final Place? place;

  /// Whose working hours the day shades, or null without the guide.
  final WorkingHours? workingHours;

  /// The instants the day begins and ends.
  final DateTime start, end;

  /// The hours the grid is tall, which a shorter day leaves shaded.
  final int hours;
  final double hourHeight;
  final DateTime now;
  final List<CalendarEvent> events;
  final SlotChosen onSlot;
  final ValueChanged<CalendarEvent> onEvent;

  @override
  State<_DayColumn> createState() => _DayColumnState();
}

/// Taps choose a slot; a mouse drag, or a long press and drag on touch,
/// chooses a span of slots.
class _DayColumnState extends State<_DayColumn> {
  /// Minutes from the day's start where a drag began and where it is now.
  (int, int)? _drag;

  int get _dayMinutes => widget.end.difference(widget.start).inMinutes;

  int _minutesAt(Offset position) =>
      (position.dy / widget.hourHeight * 60).floor();

  void _tap(TapUpDetails details) {
    final minutes =
        _minutesAt(details.localPosition) ~/ _slotMinutes * _slotMinutes;
    if (minutes < _dayMinutes) {
      widget.onSlot(widget.start.add(Duration(minutes: minutes)), null);
    }
  }

  void _dragStart(Offset position) {
    final minutes = _minutesAt(position);
    if (minutes < _dayMinutes) setState(() => _drag = (minutes, minutes));
  }

  void _dragUpdate(Offset position) {
    if (_drag case (final anchor, _)) {
      setState(() => _drag = (anchor, _minutesAt(position)));
    }
  }

  void _dragEnd() {
    final drag = _drag;
    if (drag == null) return;
    setState(() => _drag = null);
    final (from, to) = slotSpan(drag.$1, drag.$2, _dayMinutes);
    widget.onSlot(
      widget.start.add(Duration(minutes: from)),
      Duration(minutes: to - from),
    );
  }

  void _dragCancel() => setState(() => _drag = null);

  Map<Type, GestureRecognizerFactory> get _gestures => {
    TapGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
          TapGestureRecognizer.new,
          (r) => r.onTapUp = _tap,
        ),
    VerticalDragGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<VerticalDragGestureRecognizer>(
          () => VerticalDragGestureRecognizer(
            supportedDevices: {PointerDeviceKind.mouse},
          ),
          (r) {
            r.dragStartBehavior = DragStartBehavior.down;
            r.onStart = (d) => _dragStart(d.localPosition);
            r.onUpdate = (d) => _dragUpdate(d.localPosition);
            r.onEnd = (_) => _dragEnd();
            r.onCancel = _dragCancel;
          },
        ),
    LongPressGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(
            supportedDevices: {
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
              PointerDeviceKind.invertedStylus,
            },
          ),
          (r) {
            r.onLongPressStart = (d) {
              HapticFeedback.selectionClick();
              _dragStart(d.localPosition);
            };
            r.onLongPressMoveUpdate = (d) => _dragUpdate(d.localPosition);
            r.onLongPressEnd = (_) => _dragEnd();
            r.onLongPressCancel = _dragCancel;
          },
        ),
  };

  @override
  Widget build(BuildContext context) {
    final _DayColumn(
      :place,
      :workingHours,
      :start,
      :end,
      :hours,
      :hourHeight,
      :now,
      :events,
    ) = widget;
    final theme = Theme.of(context);
    final placed = layoutDay(events, start, end);
    final dayMinutes = _dayMinutes;
    final nowMinutes = now.difference(start).inMinutes;
    final selection = switch (_drag) {
      (final anchor, final current) => slotSpan(anchor, current, dayMinutes),
      null => null,
    };

    return LayoutBuilder(
      builder: (context, size) {
        final width = size.maxWidth;
        return Stack(
          children: [
            Positioned.fill(
              child: RawGestureDetector(
                behavior: HitTestBehavior.opaque,
                gestures: _gestures,
                child: CustomPaint(
                  painter: switch (workingHours) {
                    final w? => WorkingHoursPainter(
                      bands: workingHoursMarks(
                        w.zone,
                        start,
                        end,
                        hourHeight,
                        startMinute: w.startMinute,
                        endMinute: w.endMinute,
                      ),
                      brightness: theme.brightness,
                    ),
                    null => null,
                  },
                  child: CustomPaint(
                    painter: switch (place) {
                      final place? => DaylightPainter(
                        marks: daylightMarks(place, start, end, hourHeight),
                        brightness: theme.brightness,
                      ),
                      null => null,
                    },
                    foregroundPainter: _HourLines(
                      line: theme.dividerColor,
                      halfLine: theme.dividerColor.withValues(alpha: 0.35),
                      hours: hours,
                      hourHeight: hourHeight,
                    ),
                  ),
                ),
              ),
            ),
            if (dayMinutes < hours * 60)
              Positioned(
                top: dayMinutes / 60 * hourHeight,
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
                top: p.startMinutes / 60 * hourHeight,
                height: max(p.lengthMinutes, 22) / 60 * hourHeight - 1,
                left: width * p.column / p.columns + 1,
                width: width / p.columns - 2,
                child: EventBlock(
                  p.event,
                  onTap: () => widget.onEvent(p.event),
                ),
              ),
            if (selection case (final from, final to))
              Positioned(
                top: from / 60 * hourHeight,
                height: (to - from) / 60 * hourHeight,
                left: 1,
                right: 1,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    alignment: Alignment.topLeft,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.2),
                      border: Border.all(color: theme.colorScheme.primary),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${formatClock(start.add(Duration(minutes: from)))}'
                      '–${formatClock(start.add(Duration(minutes: to)))}',
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ),
              ),
            if (nowMinutes >= 0 && nowMinutes < dayMinutes)
              Positioned(
                top: nowMinutes / 60 * hourHeight - 1,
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
  _HourLines({
    required this.line,
    required this.halfLine,
    required this.hours,
    required this.hourHeight,
  });

  final Color line, halfLine;
  final int hours;
  final double hourHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Paint()..color = line;
    final half = Paint()..color = halfLine;
    for (var h = 0; h < hours; h++) {
      final y = h * hourHeight;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), full);
      if (hourHeight < 30) continue;
      canvas.drawLine(
        Offset(0, y + hourHeight / 2),
        Offset(size.width, y + hourHeight / 2),
        half,
      );
    }
    canvas.drawLine(Offset.zero, Offset(0, size.height), full);
  }

  @override
  bool shouldRepaint(_HourLines old) =>
      old.line != line ||
      old.halfLine != halfLine ||
      old.hours != hours ||
      old.hourHeight != hourHeight;
}

/// The slots a drag from [anchor] to [current] minutes covers, as minutes
/// from the day's start to the end of the last slot, within the day's
/// [dayMinutes].
(int, int) slotSpan(int anchor, int current, int dayMinutes) {
  int slot(int minutes) =>
      minutes.clamp(0, dayMinutes - 1) ~/ _slotMinutes * _slotMinutes;
  final (a, c) = (slot(anchor), slot(current));
  return (min(a, c), min(max(a, c) + _slotMinutes, dayMinutes));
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
