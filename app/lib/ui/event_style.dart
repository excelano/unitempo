// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';

/// The fill and text colors of a calendar, by its place in the list.
(Color, Color) calendarColors(BuildContext context, String calendarId) {
  final scheme = Theme.of(context).colorScheme;
  final palette = [
    (scheme.primaryContainer, scheme.onPrimaryContainer),
    (scheme.tertiaryContainer, scheme.onTertiaryContainer),
    (scheme.secondaryContainer, scheme.onSecondaryContainer),
  ];
  final calendars = AppScope.of(context).store.calendars;
  final index = calendars.indexWhere((c) => c.id == calendarId);
  return palette[index < 0 ? 0 : index % palette.length];
}

IconData attendeeStatusIcon(AttendeeStatus status) => switch (status) {
  AttendeeStatus.accepted => Icons.check_circle_outline,
  AttendeeStatus.tentative => Icons.help_outline,
  AttendeeStatus.declined => Icons.cancel_outlined,
  AttendeeStatus.needsAction => Icons.schedule,
};

IconData responseIcon(Response? response) => switch (response) {
  Response.accepted => Icons.check_circle_outline,
  Response.tentative => Icons.help_outline,
  Response.declined => Icons.cancel_outlined,
  null => Icons.mail_outline,
};

String attendeeStatusLabel(BuildContext context, AttendeeStatus status) {
  final l = context.l10n;
  return switch (status) {
    AttendeeStatus.accepted => l.statusAccepted,
    AttendeeStatus.tentative => l.statusTentative,
    AttendeeStatus.declined => l.statusDeclined,
    AttendeeStatus.needsAction => l.statusNeedsAction,
  };
}

/// Response badges: on the user's own event, a count of each attendee
/// status; on an invitation, the user's own answer.
class ResponseBadges extends StatelessWidget {
  const ResponseBadges(this.event, {super.key, this.color, this.size = 12});

  final CalendarEvent event;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: size, color: color);
    if (event.isInvitation) {
      return Tooltip(
        message: event.awaitingAnswer
            ? context.l10n.awaitingAnswer
            : attendeeStatusLabel(context, _statusOf(event.userResponse!)),
        child: Icon(
          responseIcon(event.userResponse),
          size: size + 2,
          color: color,
        ),
      );
    }
    final counts = <AttendeeStatus, int>{};
    for (final a in event.attendees) {
      counts[a.status] = (counts[a.status] ?? 0) + 1;
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final status in AttendeeStatus.values)
          if (counts[status] case final n?) ...[
            Icon(attendeeStatusIcon(status), size: size + 1, color: color),
            Text('$n ', style: style),
          ],
      ],
    );
  }
}

AttendeeStatus _statusOf(Response response) => switch (response) {
  Response.accepted => AttendeeStatus.accepted,
  Response.tentative => AttendeeStatus.tentative,
  Response.declined => AttendeeStatus.declined,
};

/// `CST Thu 19:00 −1d`: an instant's wall clock in [zone].
String localLabel(BuildContext context, DateTime instant, String zone) {
  final local = localTime(instant, zone);
  final flag = formatDayOffset(local.dayOffset);
  final clock = formatLocal(local, locale: context.timeLocale);
  return [
    zoneAbbreviation(zone, instant),
    clock,
    if (flag.isNotEmpty) flag,
  ].join(' ');
}

/// [child] with a dashed rounded outline when [dashed]: an invitation held
/// in Unitempo, in no calendar yet.
class DashedOutline extends StatelessWidget {
  const DashedOutline({
    super.key,
    required this.dashed,
    required this.color,
    required this.child,
  });

  final bool dashed;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => dashed
      ? CustomPaint(foregroundPainter: _Dashes(color), child: child)
      : child;
}

class _Dashes extends CustomPainter {
  _Dashes(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.75),
          const Radius.circular(6),
        ),
      );
    for (final metric in outline.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 8) {
        canvas.drawPath(metric.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => old.color != color;
}
