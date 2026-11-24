// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import 'calendar_label.dart';
import 'event_style.dart';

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
                        secondary: CircleAvatar(
                          radius: 6,
                          backgroundColor: calendarColors(context, c.id).$1,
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
