// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';

import '../app.dart';

/// The keys the home page and the event editor take, by what they do.
Future<void> showShortcutsDialog(BuildContext context) {
  final l = context.l10n;
  final home = [
    (l.previous, [l.keyPageUp]),
    (l.next, [l.keyPageDown]),
    (l.today, [l.keyHome, l.keyToday.toUpperCase()]),
    (l.viewDay, [l.keyDay.toUpperCase()]),
    (l.viewWeek, [l.keyWeek.toUpperCase()]),
    (l.viewMonth, [l.keyMonth.toUpperCase()]),
    (l.viewAgenda, [l.keyAgenda.toUpperCase()]),
    (l.newEvent, [l.keyNewEvent.toUpperCase()]),
    (l.search, [l.keySearch]),
    (l.showShortcuts, ['?']),
  ];
  final editor = [
    (l.save, [l.keySave]),
    (l.closeEditor, [l.keyClose]),
  ];
  return showDialog<void>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      Widget row((String, List<String>) entry) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(entry.$1)),
            for (final key in entry.$2)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(key, style: theme.textTheme.labelMedium),
                  ),
                ),
              ),
          ],
        ),
      );
      return AlertDialog(
        title: Text(l.keyboardShortcuts),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                ...home.map(row),
                const SizedBox(height: 16),
                Text(l.keysInEditor, style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                ...editor.map(row),
              ],
            ),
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
}
