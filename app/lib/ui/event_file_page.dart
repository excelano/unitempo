// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';
import 'calendar_label.dart';
import 'event_style.dart';

/// The events of a file from a booking service or a shared calendar, and
/// the calendar they are added to. Adding schedules no one.
class EventFilePage extends StatefulWidget {
  const EventFilePage({super.key, required this.events});

  final List<ReceivedInvitation> events;

  @override
  State<EventFilePage> createState() => _EventFilePageState();
}

class _EventFilePageState extends State<EventFilePage> {
  String? _chosenCalendar;
  var _adding = false;

  Future<void> _add(String calendarId) async {
    final store = AppScope.of(context).store;
    final navigator = Navigator.of(context);
    final l = context.l10n;
    setState(() => _adding = true);
    try {
      final added = await store.addEvents(calendarId, widget.events);
      messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(l.eventsAdded(added))),
      );
      navigator.pop();
    } on Object catch (e) {
      messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(l.actionFailed('$e'))),
      );
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scope = AppScope.of(context);
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: scope.store,
      builder: (context, _) {
        final calendars = scope.store.copyCalendars;
        final calendarId =
            calendars.where((c) => c.id == _chosenCalendar).firstOrNull?.id ??
            calendars.firstOrNull?.id;
        return Scaffold(
          appBar: AppBar(title: Text(l.eventFileTitle)),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final event in widget.events) _EventRow(event),
              const SizedBox(height: 8),
              if (calendarId == null)
                Text(l.noCalendarForEvents, style: theme.textTheme.bodySmall)
              else ...[
                DropdownButtonFormField<String>(
                  key: ValueKey(calendarId),
                  initialValue: calendarId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: l.addEventsTo,
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final c in calendars)
                      DropdownMenuItem(
                        value: c.id,
                        child: Text(
                          calendarLabel(
                            c,
                            manyAccounts: scope.store.manyAccounts,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) => setState(() => _chosenCalendar = id),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton(
                    onPressed: _adding ? null : () => _add(calendarId),
                    child: Text(l.addEvents(widget.events.length)),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow(this.event);

  final ReceivedInvitation event;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final theme = Theme.of(context);
    final locale = context.timeLocale;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(event.title, style: theme.textTheme.titleMedium),
          Text(
            event.allDay
                ? formatLongDate(event.startUtc, locale: locale, year: true)
                : formatLong(event.startUtc, locale: locale),
          ),
          if (!event.allDay && context.showLocalTime)
            Text(
              localLabel(context, event.startUtc, scope.deviceZone),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}
