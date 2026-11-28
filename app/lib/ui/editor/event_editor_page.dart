// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../../app.dart';
import '../../state/calendar_store.dart';
import '../days.dart';
import '../attempt.dart';
import '../calendar_label.dart';
import 'conflicts.dart';
import 'send_preview.dart';

enum _SeriesEnd { never, count, until }

const _durations = [15, 30, 45, 60, 90, 120, 180];
const _conflictWindow = Duration(days: 84);
const _noteWindow = Duration(days: 365);
const _maxCounterpartZones = 3;
final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Creates an event at [start], or edits [editing], which the user
/// organizes and which is not part of a series.
class EventEditorPage extends StatefulWidget {
  const EventEditorPage({
    super.key,
    required this.start,
    this.length,
    this.editing,
    this.copying,
  });

  final DateTime start;

  /// The new event's length, or the default.
  final Duration? length;
  final CalendarEvent? editing;

  /// An event the new one starts as a copy of: its title, length, place,
  /// link and calendar, and its attendees when the user organizes it.
  final CalendarEvent? copying;

  @override
  State<EventEditorPage> createState() => _EventEditorPageState();
}

class _EventEditorPageState extends State<EventEditorPage> {
  late final _source = widget.editing ?? widget.copying;
  late final _title = TextEditingController(text: _source?.title);
  late final _startText = TextEditingController(text: formatIso(widget.start));
  late final _attendees = TextEditingController(
    text: (_source?.userIsOrganizer ?? false)
        ? _source!.attendees.map((a) => a.email).join(', ')
        : null,
  );
  late final _location = TextEditingController(text: _source?.location);
  late final _link = TextEditingController(text: _source?.onlineMeetingUrl);
  late final _interval = TextEditingController(text: '1');
  late final _count = TextEditingController(text: '10');

  late DateTime _start = widget.start;
  String? _startError;
  late int _minutes = (_source?.duration ?? widget.length)?.inMinutes ?? 60;
  RecurrenceFrequency? _frequency;
  late Set<int> _weekdays = {_start.weekday};
  var _end = _SeriesEnd.never;
  DateTime? _untilDay;
  String? _calendarId;

  /// Whether the event is on its way to the calendar.
  bool _saving = false;
  TimeLocale? _invitationLocale;
  var _counterpartZones = <String>[];
  var _conflicts = <CalendarEvent>[];
  var _conflictCheck = 0;

  bool get _editing => widget.editing != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = AppScope.of(context).settings;
    final writable = AppScope.of(context).store.writableCalendars;
    _calendarId ??=
        widget.editing?.calendarId ??
        writable
            .where((c) => c.id == widget.copying?.calendarId)
            .firstOrNull
            ?.id ??
        (writable.where((c) => settings.shows(c.accountId, c.id)).firstOrNull ??
                writable.firstOrNull)
            ?.id;
    _invitationLocale ??= context.invitationLocale;
    if (_conflictCheck == 0) _checkConflicts();
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _startText,
      _attendees,
      _location,
      _link,
      _interval,
      _count,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Whether the chosen calendar's server sends invitations.
  bool get _canInvite =>
      AppScope.of(context).store.calendar(_calendarId ?? '')?.canInvite ?? true;

  List<String> get _emails => [
    if (_canInvite)
      for (final part in _attendees.text.split(RegExp(r'[,;\s]+')))
        if (part.isNotEmpty) part,
  ];

  /// Whether the chosen calendar's server sends a series to attendees.
  bool get _canInviteToSeries =>
      AppScope.of(context).store
          .calendar(_calendarId ?? '')
          ?.canInviteToSeries ??
      true;

  bool get _seriesTakesNoAttendees =>
      _frequency != null && !_canInviteToSeries && _emails.isNotEmpty;

  List<String> get _badEmails => [
    for (final e in _emails)
      if (!_emailPattern.hasMatch(e)) e,
  ];

  int? get _intervalValue => int.tryParse(_interval.text);
  int? get _countValue => int.tryParse(_count.text);

  /// The series as entered, or null for a single event. Throws
  /// [ArgumentError] when the entry is not a valid series.
  UtcRecurrence? get _recurrence {
    final frequency = _frequency;
    if (frequency == null) return null;
    return UtcRecurrence(
      frequency: frequency,
      interval: _intervalValue ?? 0,
      weekdays: frequency == RecurrenceFrequency.weekly ? _weekdays : const {},
      count: _end == _SeriesEnd.count ? (_countValue ?? 0) : null,
      untilUtc: _end == _SeriesEnd.until && _untilDay != null
          ? addDays(_untilDay!, 1).subtract(const Duration(milliseconds: 1))
          : null,
    );
  }

  UtcRecurrence? get _validRecurrence {
    try {
      final r = _recurrence;
      r?.occurrences(_start);
      return r;
    } on ArgumentError {
      return null;
    }
  }

  bool get _seriesInvalid => _frequency != null && _validRecurrence == null;

  List<DateTime> _occurrences(Duration window) {
    final r = _validRecurrence;
    if (r == null) return [_start];
    final end = _start.add(window);
    return r.occurrences(_start).takeWhile((t) => t.isBefore(end)).toList();
  }

  void _setStart(DateTime start, {bool fromText = false}) {
    setState(() {
      _start = start;
      _startError = null;
      _weekdays = {..._weekdays, start.weekday};
      if (!fromText) _startText.text = formatIso(start);
    });
    _checkConflicts();
  }

  void _onStartText(String text) {
    try {
      _setStart(
        parseUtc(
          text,
          locale: context.timeLocale,
          now: AppScope.of(context).nowUtc(),
        ),
        fromText: true,
      );
    } on TimeParseException catch (e) {
      setState(() => _startError = e.message);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(_start.year, _start.month, _start.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    _setStart(
      DateTime.utc(
        picked.year,
        picked.month,
        picked.day,
        _start.hour,
        _start.minute,
      ),
    );
  }

  Future<void> _pickTime() async {
    final picked = await _showClock(context, _start.hour, _start.minute);
    if (picked == null) return;
    _setStart(
      DateTime.utc(
        _start.year,
        _start.month,
        _start.day,
        picked.hour,
        picked.minute,
      ),
    );
  }

  Future<void> _pickUntil() async {
    final initial = _untilDay ?? addDays(_start, 90);
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: DateTime(_start.year, _start.month, _start.day),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(
      () => _untilDay = DateTime.utc(picked.year, picked.month, picked.day),
    );
    _checkConflicts();
  }

  Future<void> _checkConflicts() async {
    final check = ++_conflictCheck;
    final AppScope(:store, :settings) = AppScope.of(context);
    final length = Duration(minutes: _minutes);
    final starts = _occurrences(_conflictWindow);
    final events = await store.fetch(starts.first, starts.last.add(length));
    if (!mounted || check != _conflictCheck) return;
    setState(() {
      _conflicts = conflictsWith(
        [
          for (final e in events)
            if (settings.shows(e.accountId, e.calendarId)) e,
        ],
        starts,
        length,
        editingId: widget.editing?.providerId,
      );
    });
  }

  /// "From Mon 9 Mar 2026, this shows as 10:00 CDT instead of 09:00 CST",
  /// for each zone shown.
  List<String> _dstNotes() {
    if (_validRecurrence == null) return const [];
    final occurrences = _occurrences(_noteWindow);
    final zones = {AppScope.of(context).deviceZone, ..._counterpartZones};
    String wall(DateTime t, Duration offset) => formatClock(t.add(offset));
    return [
      for (final zone in zones)
        for (final c in seriesOffsetChanges(occurrences, zone))
          context.l10n.dstNote(
            formatDate(c.atUtc, locale: context.timeLocale),
            wall(c.atUtc, c.after),
            c.afterName,
            wall(c.atUtc, c.before),
            c.beforeName,
          ),
    ];
  }

  String? _repeatsText(UtcRecurrence? r) {
    if (r == null) return null;
    final l = context.l10n;
    final locale = context.timeLocale;
    final days = (r.weekdays.toList()..sort())
        .map(locale.shortWeekday)
        .join(', ');
    final pattern = switch (r.frequency) {
      RecurrenceFrequency.daily => l.repeatsDaily(r.interval),
      RecurrenceFrequency.weekly => l.repeatsWeekly(r.interval, days),
    };
    final end = switch ((r.count, r.untilUtc)) {
      (final n?, _) => l.repeatsCount(n),
      (_, final until?) => l.repeatsUntil(formatDate(until, locale: locale)),
      _ => '',
    };
    return '$pattern$end · ${formatClock(_start)} UTC';
  }

  Future<void> _save() async {
    final settings = AppScope.of(context).settings;
    final store = AppScope.of(context).store;
    final navigator = Navigator.of(context);
    final locale = _invitationLocale!;
    final emails = _emails;
    final recurrence = _validRecurrence;
    final content = EventContent(
      title: _title.text.trim(),
      startUtc: _start,
      endUtc: _start.add(Duration(minutes: _minutes)),
      attendeeEmails: emails,
      location: _location.text.trim().isEmpty ? null : _location.text.trim(),
      onlineMeetingUrl: _link.text.trim().isEmpty ? null : _link.text.trim(),
      description: emails.isNotEmpty && settings.courtesyLine
          ? courtesyLine(_start, locale: locale)
          : null,
    );
    if (emails.isNotEmpty) {
      final confirmed = await showSendPreview(
        context,
        kind: _editing ? SendKind.update : SendKind.invitation,
        title: content.title,
        startUtc: content.startUtc,
        endUtc: content.endUtc,
        recipients: emails,
        locale: locale,
        repeats: _repeatsText(recurrence),
        description: content.description,
        notes: _dstNotes(),
      );
      if (!confirmed) return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    final saved = await attempt(
      context,
      () => _editing
          ? store.update(widget.editing!, content)
          : store.create(
              NewEvent(
                calendarId: _calendarId!,
                content: content,
                recurrence: recurrence,
              ),
            ),
    );
    if (!saved) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    navigator.pop(true);
  }

  bool get _canSave =>
      _title.text.trim().isNotEmpty &&
      _startError == null &&
      _badEmails.isEmpty &&
      !_seriesInvalid &&
      !_seriesTakesNoAttendees &&
      _calendarId != null &&
      !_saving;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final store = AppScope.of(context).store;
    final hasAttendees = _emails.isNotEmpty;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
          if (_canSave) _save();
        },
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (!_saving) Navigator.of(context).maybePop();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(_editing ? l.editEvent : l.newEvent),
            bottom: _saving
                ? const PreferredSize(
                    preferredSize: Size.fromHeight(2),
                    child: LinearProgressIndicator(minHeight: 2),
                  )
                : null,
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: _canSave ? _save : null,
                  child: Text(hasAttendees ? l.previewAndSend : l.save),
                ),
              ),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, size) {
              final form = _form(context, store);
              final guides = _Guides(
                start: _start,
                locale: _invitationLocale!,
                counterpartZones: _counterpartZones,
                onCounterpartZones: (zones) =>
                    setState(() => _counterpartZones = zones),
                onStart: _setStart,
                conflicts: _conflicts,
                dstNotes: _dstNotes(),
              );
              if (size.maxWidth < 900) {
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [...form, const SizedBox(height: 16), guides],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: form,
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [guides],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _form(BuildContext context, CalendarStore store) {
    final l = context.l10n;
    final locale = context.timeLocale;
    final gap = const SizedBox(height: 16);
    final durations = {..._durations, _minutes}.toList()..sort();

    return [
      TextField(
        controller: _title,
        autofocus: !_editing,
        decoration: InputDecoration(
          labelText: l.title,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      ),
      gap,
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: _startText,
              decoration: InputDecoration(
                labelText: l.startUtc,
                helperText: l.startHelp,
                helperMaxLines: 2,
                errorText: _startError,
                errorMaxLines: 2,
                border: const OutlineInputBorder(),
              ),
              onChanged: _onStartText,
            ),
          ),
          const SizedBox(width: 8),
          IconButton.outlined(
            tooltip: l.pickDate,
            onPressed: _pickDate,
            icon: const Icon(Icons.event),
          ),
          const SizedBox(width: 4),
          IconButton.outlined(
            tooltip: l.pickTime,
            onPressed: _pickTime,
            icon: const Icon(Icons.schedule),
          ),
        ],
      ),
      gap,
      DropdownButtonFormField<int>(
        initialValue: _minutes,
        decoration: InputDecoration(
          labelText: l.duration,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final m in durations)
            DropdownMenuItem(value: m, child: Text(l.minutes(m))),
        ],
        onChanged: (m) {
          setState(() => _minutes = m!);
          _checkConflicts();
        },
      ),
      gap,
      if (!_canInvite)
        Text(l.noInvitationsHere, style: Theme.of(context).textTheme.bodySmall)
      else
        TextField(
          controller: _attendees,
          decoration: InputDecoration(
            labelText: l.attendeesField,
            helperText: l.attendeesHelp,
            errorText: _badEmails.isNotEmpty
                ? l.badEmails(_badEmails.join(', '))
                : _seriesTakesNoAttendees
                ? l.noSeriesInvitationsHere
                : null,
            errorMaxLines: 3,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
      if (_emails.isNotEmpty) ...[
        gap,
        DropdownButtonFormField<TimeLocale>(
          initialValue: _invitationLocale,
          decoration: InputDecoration(
            labelText: l.invitationLanguage,
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final t in TimeLocale.values)
              DropdownMenuItem(value: t, child: Text(languageName(context, t))),
          ],
          onChanged: (t) => setState(() => _invitationLocale = t),
        ),
      ],
      if (!_editing) ...[gap, ..._repeatFields(context, locale)],
      gap,
      DropdownButtonFormField<String>(
        initialValue: _calendarId,
        decoration: InputDecoration(
          labelText: l.calendar,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final c in store.writableCalendars)
            DropdownMenuItem(
              value: c.id,
              child: Text(
                calendarLabel(c, manyAccounts: store.manyAccounts),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: _editing ? null : (id) => setState(() => _calendarId = id),
      ),
      gap,
      TextField(
        controller: _location,
        decoration: InputDecoration(
          labelText: l.location,
          border: const OutlineInputBorder(),
        ),
      ),
      gap,
      TextField(
        controller: _link,
        decoration: InputDecoration(
          labelText: l.meetingLink,
          border: const OutlineInputBorder(),
        ),
      ),
    ];
  }

  List<Widget> _repeatFields(BuildContext context, TimeLocale locale) {
    final l = context.l10n;
    final frequency = _frequency;
    return [
      DropdownButtonFormField<RecurrenceFrequency?>(
        initialValue: frequency,
        decoration: InputDecoration(
          labelText: l.repeat,
          border: const OutlineInputBorder(),
        ),
        items: [
          DropdownMenuItem(value: null, child: Text(l.repeatNone)),
          DropdownMenuItem(
            value: RecurrenceFrequency.daily,
            child: Text(l.repeatDaily),
          ),
          DropdownMenuItem(
            value: RecurrenceFrequency.weekly,
            child: Text(l.repeatWeekly),
          ),
        ],
        onChanged: (f) {
          setState(() => _frequency = f);
          _checkConflicts();
        },
      ),
      if (frequency != null) ...[
        const SizedBox(height: 12),
        Row(
          children: [
            Text(l.every),
            const SizedBox(width: 8),
            SizedBox(
              width: 64,
              child: TextField(
                controller: _interval,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) {
                  setState(() {});
                  _checkConflicts();
                },
              ),
            ),
            const SizedBox(width: 8),
            Text(
              frequency == RecurrenceFrequency.daily
                  ? l.daysUnit(_intervalValue ?? 0)
                  : l.weeksUnit(_intervalValue ?? 0),
            ),
          ],
        ),
        if (frequency == RecurrenceFrequency.weekly) ...[
          const SizedBox(height: 12),
          Text(l.onUtcWeekdays, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            children: [
              for (var d = 1; d <= 7; d++)
                FilterChip(
                  label: Text(locale.shortWeekday(d)),
                  selected: _weekdays.contains(d),
                  onSelected: d == _start.weekday
                      ? null
                      : (on) {
                          setState(
                            () => on ? _weekdays.add(d) : _weekdays.remove(d),
                          );
                          _checkConflicts();
                        },
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        SegmentedButton<_SeriesEnd>(
          segments: [
            ButtonSegment(value: _SeriesEnd.never, label: Text(l.endNever)),
            ButtonSegment(value: _SeriesEnd.count, label: Text(l.endAfter)),
            ButtonSegment(value: _SeriesEnd.until, label: Text(l.endOn)),
          ],
          selected: {_end},
          onSelectionChanged: (s) {
            setState(() => _end = s.single);
            if (_end == _SeriesEnd.until && _untilDay == null) _pickUntil();
            _checkConflicts();
          },
        ),
        if (_end == _SeriesEnd.count) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox(
                width: 80,
                child: TextField(
                  controller: _count,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    setState(() {});
                    _checkConflicts();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Text(l.occurrencesUnit(_countValue ?? 0)),
            ],
          ),
        ],
        if (_end == _SeriesEnd.until) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pickUntil,
            icon: const Icon(Icons.event),
            label: Text(
              _untilDay == null
                  ? l.pickDate
                  : l.lastUtcDay(formatDate(_untilDay!, locale: locale)),
            ),
          ),
        ],
        if (_seriesInvalid)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              l.seriesInvalid,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _repeatsText(_validRecurrence)!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    ];
  }
}

/// The time picker on a 24-hour clock, opened at [hour]:[minute].
Future<TimeOfDay?> _showClock(BuildContext context, int hour, int minute) =>
    showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hour, minute: minute),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );

String languageName(BuildContext context, TimeLocale locale) =>
    switch (locale) {
      TimeLocale.en => context.l10n.languageEnglish,
      TimeLocale.de => context.l10n.languageGerman,
    };

/// The guides beside the start: local times, the line to say, conflicts
/// and the dates a series' local time moves.
class _Guides extends StatelessWidget {
  const _Guides({
    required this.start,
    required this.locale,
    required this.counterpartZones,
    required this.onCounterpartZones,
    required this.onStart,
    required this.conflicts,
    required this.dstNotes,
  });

  final DateTime start;
  final TimeLocale locale;
  final List<String> counterpartZones;
  final ValueChanged<List<String>> onCounterpartZones;
  final ValueChanged<DateTime> onStart;
  final List<CalendarEvent> conflicts;
  final List<String> dstNotes;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final scope = AppScope.of(context);
    final line = formatLong(start, locale: locale);
    final lineWithZones = formatLongWithZones(start, [
      scope.deviceZone,
      ...counterpartZones,
    ], locale: locale);
    final heading = theme.textTheme.labelLarge?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.lineToSay, style: heading),
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    line,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: l.copy,
                  icon: const Icon(Icons.copy),
                  onPressed: () => Clipboard.setData(ClipboardData(text: line)),
                ),
                IconButton(
                  tooltip: l.copyWithLocalTimes,
                  icon: const Icon(Icons.public),
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: lineWithZones)),
                ),
              ],
            ),
            const Divider(height: 24),
            Text(l.localTime, style: heading),
            _LocalTimeRow(
              start: start,
              zone: scope.deviceZone,
              label: zoneAbbreviation(scope.deviceZone, start),
              onStart: onStart,
            ),
            const SizedBox(height: 12),
            Text(l.theirTime, style: heading),
            for (final zone in counterpartZones)
              Row(
                children: [
                  Expanded(
                    child: _LocalTimeRow(
                      start: start,
                      zone: zone,
                      label: zoneCity(zone),
                      onStart: onStart,
                    ),
                  ),
                  IconButton(
                    tooltip: l.clearZone(zoneCity(zone)),
                    icon: const Icon(Icons.close),
                    onPressed: () => onCounterpartZones([
                      for (final z in counterpartZones)
                        if (z != zone) z,
                    ]),
                  ),
                ],
              ),
            if (counterpartZones.length < _maxCounterpartZones)
              _ZonePicker(
                key: ValueKey(counterpartZones.length),
                picked: counterpartZones,
                onSelected: (zone) =>
                    onCounterpartZones([...counterpartZones, zone]),
              ),
            const Divider(height: 24),
            Text(l.conflicts, style: heading),
            if (conflicts.isEmpty)
              Text(l.noConflicts)
            else
              for (final e in conflicts)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber,
                        size: 18,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${e.title} · ${formatCompact(e.startUtc, locale: context.timeLocale)}'
                          '–${formatClock(e.endUtc)}Z',
                        ),
                      ),
                    ],
                  ),
                ),
            if (dstNotes.isNotEmpty) ...[
              const Divider(height: 24),
              Text(l.localTimeMoves, style: heading),
              for (final note in dstNotes)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(note),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The start in one zone, with pickers that set it from that zone's clock.
class _LocalTimeRow extends StatelessWidget {
  const _LocalTimeRow({
    required this.start,
    required this.zone,
    required this.label,
    required this.onStart,
  });

  final DateTime start;
  final String zone;

  /// The device's zone by its abbreviation, a chosen one by its city.
  final String label;
  final ValueChanged<DateTime> onStart;

  Future<void> _pickDate(BuildContext context, LocalTime local) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(local.year, local.month, local.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !context.mounted) return;
    _set(
      context,
      DateTime.utc(
        picked.year,
        picked.month,
        picked.day,
        local.hour,
        local.minute,
      ),
    );
  }

  Future<void> _pickTime(BuildContext context, LocalTime local) async {
    final picked = await _showClock(context, local.hour, local.minute);
    if (picked == null || !context.mounted) return;
    _set(
      context,
      DateTime.utc(
        local.year,
        local.month,
        local.day,
        picked.hour,
        picked.minute,
      ),
    );
  }

  void _set(BuildContext context, DateTime wallClock) {
    if (utcFromExistingWallClock(wallClock, zone) case final utc?) {
      onStart(utc);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.skippedTime(formatClock(wallClock), label),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = context.l10n;
    final local = localTime(start, zone);
    final flag = formatDayOffset(local.dayOffset);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(label, style: theme.textTheme.bodyMedium),
                Text(
                  formatLocal(local, locale: context.timeLocale),
                  style: theme.textTheme.titleMedium,
                ),
                if (flag.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.tertiaryContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      flag,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: l.pickLocalDate(label),
            onPressed: () => _pickDate(context, local),
            icon: const Icon(Icons.event),
          ),
          IconButton(
            tooltip: l.pickLocalTime(label),
            onPressed: () => _pickTime(context, local),
            icon: const Icon(Icons.schedule),
          ),
        ],
      ),
    );
  }
}

/// The search for another zone, with the zones used recently offered as
/// chips. A zone picked here becomes the newest recent one.
class _ZonePicker extends StatelessWidget {
  const _ZonePicker({
    super.key,
    required this.picked,
    required this.onSelected,
  });

  /// The zones already shown, which are not offered again.
  final List<String> picked;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    void select(String zone) {
      settings.useZone(zone);
      onSelected(zone);
    }

    final recent = [
      for (final zone in settings.recentZones)
        if (!picked.contains(zone)) zone,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Autocomplete<String>(
          optionsBuilder: (value) =>
              zonesMatching(value.text)
                  .where((zone) => !picked.contains(zone))
                  .take(20),
          displayStringForOption: (zone) => '${zoneCity(zone)} · $zone',
          onSelected: select,
          fieldViewBuilder: (context, controller, focus, submit) => TextField(
            controller: controller,
            focusNode: focus,
            onSubmitted: (_) => submit(),
            decoration: InputDecoration(
              isDense: true,
              hintText: context.l10n.pickZone,
              helperText: context.l10n.zoneKeptOnDevice,
              helperMaxLines: 2,
              prefixIcon: const Icon(Icons.public, size: 18),
            ),
          ),
        ),
        if (recent.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final zone in recent)
                  ActionChip(
                    avatar: const Icon(Icons.history, size: 18),
                    label: Text(zoneCity(zone)),
                    tooltip: zone,
                    onPressed: () => select(zone),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
