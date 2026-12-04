// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';
import 'editor/event_editor_page.dart';
import 'editor/send_preview.dart';
import 'attempt.dart';
import 'calendar_label.dart';
import 'event_style.dart';
import 'mail_answer.dart';

class EventDetailPage extends StatefulWidget {
  const EventDetailPage({super.key, required this.event});

  final CalendarEvent event;

  @override
  State<EventDetailPage> createState() => _EventDetailPageState();
}

class _EventDetailPageState extends State<EventDetailPage> {
  late CalendarEvent _event = widget.event;
  var _loaded = false;
  var _openingSeries = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final store = AppScope.of(context).store;
    await attempt(context, () async {
      final fresh = await store.refresh(_event);
      if (mounted) setState(() => _event = fresh);
    });
  }

  Future<void> _respond(Response response) async {
    final store = AppScope.of(context).store;
    if (await attempt(context, () => store.respond(_event, response)) &&
        mounted) {
      await _refresh();
    }
  }

  Future<void> _answerByMail(Response response) async {
    final store = AppScope.of(context).store;
    final event = _event;
    if (await showMailAnswer(
          context,
          subject: store.mailInvitation(event).then(copySubject),
          response: response,
          send: (message, sender, _) => store.answerByMail(
            event,
            response,
            message,
            sender.account,
            sender.password,
          ),
        ) &&
        mounted) {
      await _refresh();
    }
  }

  Future<void> _removeCopy() async {
    final l = context.l10n;
    final store = AppScope.of(context).store;
    final navigator = Navigator.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.removeCopyTitle(_event.title)),
        content: Text(l.removeCopyBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.back),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.remove),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final event = _event;
    final removed = await attempt(context, () async {
      final wholeSeries =
          event.seriesId != null &&
          (!event.cancelled || (await store.series(event)).cancelled);
      await (wholeSeries ? store.cancelSeries(event) : store.cancel(event));
    });
    if (removed) navigator.pop();
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            EventEditorPage(start: _event.startUtc, editing: _event),
      ),
    );
    if (saved == true) await _refresh();
  }

  Future<void> _editSeries() async {
    final store = AppScope.of(context).store;
    final navigator = Navigator.of(context);
    setState(() => _openingSeries = true);
    CalendarEvent? master;
    late SeriesRule rule;
    final read = await attempt(context, () async {
      master = await store.series(_event);
      rule = await store.seriesRule(_event);
    });
    if (!mounted) return;
    setState(() => _openingSeries = false);
    if (!read) return;
    final saved = await navigator.push<bool>(
      MaterialPageRoute(
        builder: (_) => EventEditorPage(
          start: rule.startUtc,
          editing: master,
          occurrence: _event,
          series: rule,
        ),
      ),
    );
    if (saved == true && mounted) navigator.pop();
  }

  Future<void> _duplicate() => Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => EventEditorPage(start: _event.startUtc, copying: _event),
    ),
  );

  Future<void> _cancel({required bool wholeSeries}) async {
    final store = AppScope.of(context).store;
    final navigator = Navigator.of(context);
    final confirmed = await showSendPreview(
      context,
      kind: wholeSeries
          ? SendKind.cancelSeries
          : _event.seriesId != null
          ? SendKind.cancelOccurrence
          : SendKind.cancel,
      title: _event.title,
      startUtc: _event.startUtc,
      endUtc: _event.endUtc,
      recipients: [for (final a in _event.attendees) a.email],
    );
    if (!confirmed || !mounted) return;
    final done = await attempt(
      context,
      () => switch ((wholeSeries, _event.seriesId)) {
        (true, _) => store.cancelSeries(_event),
        (false, _?) => store.cancelOccurrence(_event),
        (false, null) => store.cancel(_event),
      },
    );
    if (done) navigator.pop();
  }

  /// The calendars the whole series can move to as itself.
  List<Calendar> get _seriesTargets {
    final store = AppScope.of(context).store;
    return [
      if (_event.seriesId != null && _event.userIsOrganizer)
        for (final c in store.writableCalendars)
          if (c.id != _event.calendarId && store.movesSeries(_event, c.id)) c,
    ];
  }

  Future<void> _moveSeries() async {
    final store = AppScope.of(context).store;
    final navigator = Navigator.of(context);
    final target = await showDialog<Calendar>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.l10n.moveSeriesTo),
        children: [
          for (final c in _seriesTargets)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(c),
              child: Text(c.name),
            ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    if (_event.attendees.isNotEmpty) {
      final series = await store.series(_event);
      if (!mounted) return;
      final confirmed = await showSendPreview(
        context,
        kind: SendKind.update,
        title: series.title,
        startUtc: series.startUtc,
        endUtc: series.endUtc,
        recipients: [for (final a in series.attendees) a.email],
        explanation: context.l10n.previewMoveUpdate(target.name),
      );
      if (!confirmed || !mounted) return;
    }
    if (await attempt(context, () => store.moveSeries(_event, target.id))) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scope = AppScope.of(context);
    final theme = Theme.of(context);
    final locale = context.timeLocale;
    final e = _event;
    final calendar = scope.store.calendar(e.calendarId);
    final minutes = e.duration.inMinutes;

    return Scaffold(
      appBar: AppBar(title: Text(e.title)),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              e.allDay
                  ? formatLongDate(e.startUtc, locale: locale, year: true)
                  : formatLong(e.startUtc, locale: locale),
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              e.allDay ? l.allDay : l.untilTime(formatClock(e.endUtc), minutes),
            ),
            if (!e.allDay && context.showLocalTime)
              Text(
                localLabel(context, e.startUtc, scope.deviceZone),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 16),
            if (calendar != null)
              _Fact(
                icon: Icons.calendar_today_outlined,
                text: calendarLabel(
                  calendar,
                  manyAccounts: scope.store.manyAccounts,
                ),
              ),
            if (e.seriesId != null)
              _Fact(icon: Icons.repeat, text: l.partOfSeries),
            if (e.organizerEmail != null && !e.userIsOrganizer)
              _Fact(
                icon: Icons.person_outline,
                text: l.organizedBy(e.organizerEmail!),
              ),
            if (e.location case final location?)
              _Fact(icon: Icons.place_outlined, text: location),
            if (e.onlineMeetingUrl case final url?)
              _Fact(icon: Icons.videocam_outlined, text: url, selectable: true),
            if (e.notes case final notes?)
              _Fact(icon: Icons.notes_outlined, text: notes, selectable: true),
            if (e.isInvitation) ...[
              const SizedBox(height: 16),
              Text(
                e.awaitingAnswer && !e.cancelled
                    ? l.awaitingAnswer
                    : l.yourAnswer,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              SegmentedButton<Response>(
                emptySelectionAllowed: true,
                segments: [
                  ButtonSegment(
                    value: Response.accepted,
                    label: Text(l.accept),
                  ),
                  ButtonSegment(
                    value: Response.tentative,
                    label: Text(l.tentative),
                  ),
                  ButtonSegment(
                    value: Response.declined,
                    label: Text(l.decline),
                  ),
                ],
                selected: {?e.userResponse},
                onSelectionChanged: e.canRespond
                    ? (s) {
                        if (s.isEmpty) return;
                        e.answerByMail
                            ? _answerByMail(s.single)
                            : _respond(s.single);
                      }
                    : null,
              ),
              if (!e.canRespond && !e.answerByMail && !e.cancelled) ...[
                const SizedBox(height: 8),
                Text(l.answerInAppleApps, style: theme.textTheme.bodySmall),
              ],
              if (e.cancelled) ...[
                const SizedBox(height: 12),
                Text(l.organizerCancelled),
              ],
              if (e.cancelled || e.answerByMail) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _removeCopy,
                    icon: const Icon(Icons.delete_outline),
                    label: Text(l.removeFromCalendar),
                  ),
                ),
              ],
            ],
            if (e.attendees.isNotEmpty) ...[
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: Text(l.attendees, style: theme.textTheme.titleSmall),
                  ),
                  IconButton(
                    tooltip: l.refresh,
                    onPressed: _refresh,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (e.answersByMailMayBeMissing)
                Text(
                  l.answersByMailMayBeMissing,
                  style: theme.textTheme.bodySmall,
                ),
              for (final a in e.attendees)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(attendeeStatusIcon(a.status)),
                  title: Text(a.name ?? a.email),
                  subtitle: Text(attendeeStatusLabel(context, a.status)),
                ),
            ],
            const SizedBox(height: 24),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (e.userIsOrganizer) ...[
                  if (e.seriesId == null)
                    FilledButton.tonalIcon(
                      onPressed: _edit,
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(l.edit),
                    ),
                  if (scope.store.editsSeries(e)) ...[
                    FilledButton.tonalIcon(
                      onPressed: _openingSeries ? null : _editSeries,
                      icon: const Icon(Icons.edit_calendar_outlined),
                      label: Text(l.editSeries),
                    ),
                    OutlinedButton.icon(
                      onPressed: _edit,
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(l.editOccurrence),
                    ),
                  ],
                  OutlinedButton.icon(
                    onPressed: () => _cancel(wholeSeries: false),
                    icon: const Icon(Icons.event_busy_outlined),
                    label: Text(
                      e.seriesId != null
                          ? l.cancelOccurrence
                          : e.isPlain
                          ? l.delete
                          : l.cancelEvent,
                    ),
                  ),
                  if (e.seriesId != null)
                    OutlinedButton.icon(
                      onPressed: () => _cancel(wholeSeries: true),
                      icon: const Icon(Icons.delete_sweep_outlined),
                      label: Text(l.cancelSeries),
                    ),
                  if (_seriesTargets.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: _moveSeries,
                      icon: const Icon(Icons.drive_file_move_outline),
                      label: Text(l.moveSeries),
                    ),
                ],
                if (!e.allDay)
                  OutlinedButton.icon(
                    onPressed: _duplicate,
                    icon: const Icon(Icons.content_copy_outlined),
                    label: Text(l.duplicate),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.text,
    this.selectable = false,
  });

  final IconData icon;
  final String text;
  final bool selectable;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 12),
        Expanded(child: selectable ? SelectableText(text) : Text(text)),
      ],
    ),
  );
}
