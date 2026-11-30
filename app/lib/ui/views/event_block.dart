// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../../app.dart';
import '../calendar_colors.dart';
import '../event_style.dart';

/// An event drawn in the day and week grids.
class EventBlock extends StatelessWidget {
  const EventBlock(this.event, {super.key, required this.onTap});

  final CalendarEvent event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (fill, ink) = calendarColors(
      context,
      event.accountId,
      event.calendarId,
    );
    final scheme = Theme.of(context).colorScheme;
    final awaiting = event.awaitingAnswer;
    final declined = event.userResponse == Response.declined;
    final background = awaiting ? scheme.surface : fill;
    final text = awaiting ? scheme.onSurface : ink;
    final local = localTime(event.startUtc, AppScope.of(context).deviceZone);
    final flag = formatDayOffset(local.dayOffset);
    final showLocal = context.showLocalTime;
    final localText =
        '${formatLocal(local, locale: context.timeLocale)}${flag.isEmpty ? '' : ' $flag'}';
    final title = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: text,
      decoration: declined || event.cancelled
          ? TextDecoration.lineThrough
          : null,
    );
    final detail = TextStyle(fontSize: 11, color: text);

    return Opacity(
      opacity: declined || event.cancelled ? 0.55 : 1,
      child: DashedOutline(
        dashed: event.pending,
        color: ink,
        child: Material(
          color: background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: event.pending
                ? BorderSide.none
                : awaiting
                ? BorderSide(color: ink, width: 1.5)
                : BorderSide(color: scheme.surface, width: 0.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: LayoutBuilder(
              builder: (context, size) {
                if (size.maxWidth < 32) return const SizedBox.expand();
                final narrow = size.maxWidth < 80;
                final lines = MediaQuery.textScalerOf(context);
                final timed =
                    !event.allDay && size.maxHeight >= lines.scale(36);
                final roomy = size.maxHeight >= lines.scale(52);
                final headline = Row(
                  children: [
                    Expanded(
                      child: Text(
                        timed || event.allDay
                            ? event.title
                            : '${formatClock(event.startUtc)} ${event.title}',
                        style: title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (!event.isPlain && !narrow)
                      ResponseBadges(event, color: text, size: 10),
                  ],
                );
                return Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: narrow ? 3 : 6,
                    vertical: 3,
                  ),
                  child: !timed && !roomy
                      ? Align(alignment: Alignment.topLeft, child: headline)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            headline,
                            if (timed)
                              Text(
                                '${formatClock(event.startUtc)}–${formatClock(event.endUtc)}'
                                '${roomy || !showLocal ? '' : '  $localText'}',
                                style: detail,
                                maxLines: 1,
                                overflow: TextOverflow.clip,
                              ),
                            if (roomy && showLocal)
                              Text(
                                localText,
                                style: detail.copyWith(
                                  color: text.withValues(alpha: 0.75),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.clip,
                              ),
                          ],
                        ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
