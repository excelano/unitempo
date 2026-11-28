// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';
import 'calendar_label.dart';
import 'calendar_colors.dart';

/// Every connected calendar under its account, each with a checkbox that
/// shows or hides it.
Future<void> showCalendarsDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) {
    final l = context.l10n;
    final scope = AppScope.of(context);
    return AlertDialog(
      title: Text(l.calendars),
      contentPadding: const EdgeInsets.symmetric(vertical: 16),
      content: SizedBox(
        width: 420,
        child: ListenableBuilder(
          listenable: Listenable.merge([scope.store, scope.settings]),
          builder: (context, _) {
            final calendars = scope.store.calendars;
            final accounts = {for (final c in calendars) c.accountId};
            return ListView(
              shrinkWrap: true,
              children: [
                for (final account in accounts) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
                    child: Text(
                      accountLabel(account),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  for (final c in calendars)
                    if (c.accountId == account)
                      CheckboxListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 24,
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                        secondary: IconButton(
                          tooltip: l.calendarColor(c.name),
                          onPressed: () => _pickColor(context, c),
                          icon: CircleAvatar(
                            radius: 9,
                            backgroundColor: calendarColors(
                              context,
                              c.accountId,
                              c.id,
                            ).$1,
                          ),
                        ),
                        title: Text(c.name),
                        value: scope.settings.shows(c.accountId, c.id),
                        onChanged: (shown) => scope.settings.showCalendar(
                          c.accountId,
                          c.id,
                          shown ?? true,
                        ),
                      ),
                ],
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.done),
        ),
      ],
    );
  },
);

/// The swatches a calendar can be given, and a way back to its own color.
Future<void> _pickColor(BuildContext context, Calendar calendar) =>
    showDialog<void>(
      context: context,
      builder: (context) {
        final l = context.l10n;
        final settings = AppScope.of(context).settings;
        final chosen = settings.calendarColor(calendar.accountId, calendar.id);
        final current = baseColor(calendar, override: chosen);
        final names = [
          l.swatchRed,
          l.swatchOrange,
          l.swatchAmber,
          l.swatchLime,
          l.swatchGreen,
          l.swatchTeal,
          l.swatchBlue,
          l.swatchNavy,
          l.swatchPurple,
          l.swatchPink,
          l.swatchBrown,
          l.swatchGrey,
        ];
        void choose(int? color) {
          settings.colorCalendar(calendar.accountId, calendar.id, color);
          Navigator.of(context).pop();
        }

        return AlertDialog(
          title: Text(l.calendarColor(calendar.name)),
          content: SizedBox(
            width: 280,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, swatch) in calendarSwatches.indexed)
                  IconButton(
                    tooltip: names[i],
                    onPressed: () => choose(swatch),
                    style: IconButton.styleFrom(
                      backgroundColor: Color(swatch),
                      fixedSize: const Size(48, 48),
                    ),
                    icon: Icon(
                      Icons.check,
                      color: current == swatch
                          ? blockColors(swatch, Brightness.light).$2
                          : Colors.transparent,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: chosen == null ? null : () => choose(null),
              child: Text(
                calendar.color == null
                    ? l.calendarAutomaticColor
                    : l.calendarOwnColor,
              ),
            ),
          ],
        );
      },
    );
