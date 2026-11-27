// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';
import '../state/calendar_store.dart';
import '../state/invitations.dart';
import '../state/settings.dart';
import 'accounts_page.dart';
import 'calendars_dialog.dart';
import 'invitation_page.dart';
import 'open_invitation.dart';
import 'days.dart';
import 'editor/event_editor_page.dart';
import 'event_detail_page.dart';
import 'event_style.dart';
import 'settings_page.dart';
import 'views/agenda_view.dart';
import 'views/month_view.dart';
import 'views/time_grid.dart';

enum CalendarView { day, week, month, agenda }

const _agendaDays = 28;

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  var _view = CalendarView.week;
  DateTime? _anchor;
  int? _firstWeekday;
  bool? _localDays;
  Settings? _settings;
  late final Timer _tick;

  /// Draws the calendar again for changed settings, loading the shown
  /// range again when weeks now start on another day or days follow
  /// another clock.
  void _settingsChanged() {
    if (!mounted) return;
    final localDays = _settings!.localDays;
    if (context.firstWeekday == _firstWeekday && localDays == _localDays) {
      setState(() {});
      return;
    }
    _firstWeekday = context.firstWeekday;
    _localDays = localDays;
    _go(_anchor!);
  }

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_anchor == null) {
      _settings = AppScope.of(context).settings..addListener(_settingsChanged);
      _firstWeekday = context.firstWeekday;
      _localDays = _settings!.localDays;
      _go(context.dayFrame.dayOf(AppScope.of(context).nowUtc()));
    }
  }

  @override
  void dispose() {
    _settings?.removeListener(_settingsChanged);
    _tick.cancel();
    super.dispose();
  }

  DateTime get _weekStart => weekStartOf(_anchor!, context.firstWeekday);

  /// The Monday of the ISO week the shown week mostly falls in.
  DateTime get _weekMonday => mondayOf(addDays(_weekStart, 3));

  (DateTime, DateTime) get _range => _rangeAt(_anchor!);

  /// The days the view shows around [anchor], as (first, day after last).
  (DateTime, DateTime) _rangeAt(DateTime anchor) {
    final first = switch (_view) {
      CalendarView.day || CalendarView.agenda => anchor,
      CalendarView.week => weekStartOf(anchor, context.firstWeekday),
      CalendarView.month => MonthView.firstShown(
        firstOfMonth(anchor),
        context.firstWeekday,
      ),
    };
    return (
      first,
      addDays(first, switch (_view) {
        CalendarView.day => 1,
        CalendarView.week => 7,
        CalendarView.month => 42,
        CalendarView.agenda => _agendaDays,
      }),
    );
  }

  /// The anchor [direction] pages from [anchor]: back when negative.
  DateTime _paged(DateTime anchor, int direction) => switch (_view) {
    CalendarView.day => addDays(anchor, direction),
    CalendarView.week => addDays(anchor, 7 * direction),
    CalendarView.month => firstOfMonth(anchor, direction),
    CalendarView.agenda => addDays(anchor, _agendaDays * direction),
  };

  /// Shows the range around [anchor], and has the store read the pages
  /// before and after it.
  void _go(DateTime anchor, [CalendarView? view]) {
    setState(() {
      _anchor = anchor;
      if (view != null) _view = view;
    });
    final frame = context.dayFrame;
    (DateTime, DateTime) instants(DateTime anchor) {
      final (from, to) = _rangeAt(anchor);
      return (frame.start(from), frame.start(to));
    }

    final (from, to) = instants(anchor);
    AppScope.of(context).store.show(
      from,
      to,
      neighbours: [instants(_paged(anchor, -1)), instants(_paged(anchor, 1))],
    );
  }

  void _step(int direction) => _go(_paged(_anchor!, direction));

  String _title(BuildContext context) {
    final locale = context.timeLocale;
    final anchor = _anchor!;
    return switch (_view) {
      CalendarView.day => formatDate(anchor, locale: locale),
      CalendarView.week => context.l10n.weekTitle(
        '${locale.month(_weekMonday.month)} ${_weekMonday.year}',
        _isoWeek(_weekMonday),
      ),
      CalendarView.month => '${locale.month(anchor.month)} ${anchor.year}',
      CalendarView.agenda => context.l10n.agendaTitle(
        formatDate(anchor, locale: locale),
      ),
    };
  }

  Future<void> _openEditor(DateTime start) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => EventEditorPage(start: start)));

  Future<void> _openEvent(CalendarEvent event) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => event.pending
          ? InvitationPage(
              uid: event.providerId.substring(pendingPrefix.length),
            )
          : EventDetailPage(event: event),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final l = context.l10n;
    final now = scope.nowUtc();
    final theme = Theme.of(context);
    final phone = context.isPhone;
    void openPage(Widget page) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

    final switcher = SegmentedButton<CalendarView>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(value: CalendarView.day, label: Text(l.viewDay)),
        ButtonSegment(value: CalendarView.week, label: Text(l.viewWeek)),
        ButtonSegment(value: CalendarView.month, label: Text(l.viewMonth)),
        ButtonSegment(value: CalendarView.agenda, label: Text(l.viewAgenda)),
      ],
      selected: {_view},
      onSelectionChanged: (s) => _go(_anchor!, s.single),
    );

    // Wide enough for the switcher centred on the title row, saving a row.
    final wide = MediaQuery.sizeOf(context).width >= 1000;

    return Scaffold(
      appBar: AppBar(
        notificationPredicate: (_) => false,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_title(context)),
            Text(
              context.showLocalTime
                  ? l.nowLine(
                      formatClock(now),
                      localLabel(context, now, scope.deviceZone),
                    )
                  : l.nowUtc(formatClock(now)),
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          if (!phone)
            IconButton(
              tooltip: l.previous,
              icon: const Icon(Icons.chevron_left),
              onPressed: () => _step(-1),
            ),
          TextButton(
            onPressed: () => _go(context.dayFrame.dayOf(now)),
            child: Text(l.today),
          ),
          ListenableBuilder(
            listenable: scope.invitations,
            builder: (context, _) {
              final count = scope.invitations.pending.length;
              if (count == 0) return const SizedBox.shrink();
              return IconButton(
                tooltip: l.pendingInvitations(count),
                icon: Badge.count(
                  count: count,
                  child: const Icon(Icons.mark_email_unread_outlined),
                ),
                onPressed: () => openPage(const PendingInvitationsPage()),
              );
            },
          ),
          if (phone)
            PopupMenuButton<_More>(
              tooltip: l.more,
              onSelected: (choice) => switch (choice) {
                _More.calendars => showCalendarsDialog(context),
                _More.openInvitation => pickInvitationFile(),
                _More.accounts => openPage(const AccountsPage()),
                _More.settings => openPage(const SettingsPage()),
              },
              itemBuilder: (_) => [
                for (final (choice, label) in [
                  (_More.calendars, l.calendars),
                  (_More.openInvitation, l.openInvitation),
                  (_More.accounts, l.accounts),
                  (_More.settings, l.settings),
                ])
                  PopupMenuItem(value: choice, child: Text(label)),
              ],
            )
          else ...[
            IconButton(
              tooltip: l.next,
              icon: const Icon(Icons.chevron_right),
              onPressed: () => _step(1),
            ),
            IconButton(
              tooltip: l.calendars,
              icon: const Icon(Icons.layers_outlined),
              onPressed: () => showCalendarsDialog(context),
            ),
            IconButton(
              tooltip: l.openInvitation,
              icon: const Icon(Icons.file_open_outlined),
              onPressed: pickInvitationFile,
            ),
            IconButton(
              tooltip: l.accounts,
              icon: const Icon(Icons.account_circle_outlined),
              onPressed: () => openPage(const AccountsPage()),
            ),
            IconButton(
              tooltip: l.settings,
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => openPage(const SettingsPage()),
            ),
          ],
          const SizedBox(width: 8),
        ],
        flexibleSpace: wide ? SafeArea(child: Center(child: switcher)) : null,
        bottom: wide
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(52),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: switcher,
                ),
              ),
      ),
      body: ListenableBuilder(
        listenable: scope.store,
        builder: (context, _) => Column(
          children: [
            for (final MapEntry(key: account, value: error)
                in scope.store.errors.entries)
              Container(
                width: double.infinity,
                color: theme.colorScheme.errorContainer,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Text(
                  l.readFailed(
                    account,
                    error is ReadTimedOut
                        ? l.noAnswerWithin(scope.store.readTimeout.inSeconds)
                        : '$error',
                  ),
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
              ),
            Expanded(
              child: Stack(
                children: [
                  GestureDetector(
                    onHorizontalDragEnd: (details) {
                      final velocity = details.primaryVelocity ?? 0;
                      if (velocity.abs() > 300) {
                        _step(velocity < 0 ? 1 : -1);
                      }
                    },
                    child: _body([
                      for (final e in scope.store.events)
                        if (scope.settings.shows(e.accountId, e.calendarId)) e,
                    ]),
                  ),
                  if (scope.store.loading)
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(_nextHour(now)),
        icon: const Icon(Icons.add),
        label: Text(l.newEvent),
      ),
    );
  }

  Widget _body(List<CalendarEvent> events) {
    final (from, _) = _range;
    return switch (_view) {
      CalendarView.day || CalendarView.week => TimeGrid(
        days: [
          for (var d = 0; d < (_view == CalendarView.day ? 1 : 7); d++)
            addDays(from, d),
        ],
        events: events,
        onSlot: _openEditor,
        onEvent: _openEvent,
        onDay: (day) => _go(day, CalendarView.day),
      ),
      CalendarView.month => MonthView(
        month: firstOfMonth(_anchor!),
        events: events,
        onDay: (day) => _go(day, CalendarView.day),
        onEvent: _openEvent,
      ),
      CalendarView.agenda => AgendaView(
        from: from,
        events: events,
        onEvent: _openEvent,
      ),
    };
  }
}

DateTime _nextHour(DateTime now) =>
    DateTime.utc(now.year, now.month, now.day, now.hour + 1);

/// The ISO 8601 week number of the week starting on [monday].
int _isoWeek(DateTime monday) {
  final thursday = addDays(monday, 3);
  final firstThursday = mondayOf(DateTime.utc(thursday.year, 1, 4))
      .add(const Duration(days: 3));
  return thursday.difference(firstThursday).inDays ~/ 7 + 1;
}

/// The entries of the phone's overflow menu.
enum _More { calendars, openInvitation, accounts, settings }
