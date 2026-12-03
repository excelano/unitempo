// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';
import '../l10n/app_localizations.dart';
import '../state/calendar_store.dart';
import '../state/invitations.dart';
import '../state/settings.dart';
import 'accounts_page.dart';
import 'calendars_dialog.dart';
import 'invitation_page.dart';
import 'long_wait.dart';
import 'open_invitation.dart';
import 'days.dart';
import 'editor/event_editor_page.dart';
import 'event_detail_page.dart';
import 'event_style.dart';
import 'settings_page.dart';
import 'shortcuts.dart';
import 'search_page.dart';
import 'views/agenda_view.dart';
import 'views/month_view.dart';
import 'views/time_grid.dart';

enum CalendarView { day, week, month, agenda }

const _agendaDays = 28;

/// How far the mouse wheel turns to page a month, about one notch.
const _wheelNotch = 50.0;

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late CalendarView _view;
  final _switcherKey = GlobalKey();
  final _titleKey = GlobalKey();
  final _actionsKey = GlobalKey();
  var _switcherInTitle = false;
  DateTime? _anchor;
  int? _firstWeekday;
  bool? _localDays;
  Settings? _settings;
  late final Timer _tick;

  /// The touches on the calendar now, and whether more than one has been
  /// down since the first of them, which makes the gesture a pinch rather
  /// than a swipe.
  final _touches = <int>{};
  var _pinched = false;

  /// How far the wheel has turned toward the next month page.
  var _wheel = 0.0;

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
      _view = context.isPhone ? CalendarView.day : CalendarView.week;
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

  /// Pages forward on a swipe left or up, back on a swipe right or down.
  void _swiped(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (!_pinched && velocity.abs() > 300) _step(velocity < 0 ? 1 : -1);
  }

  /// The mouse wheel pages the months a notch at a time.
  void _wheeled(PointerSignalEvent event) {
    if (_view != CalendarView.month || event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      _wheel += (event as PointerScrollEvent).scrollDelta.dy;
      if (_wheel.abs() < _wheelNotch) return;
      _step(_wheel.sign.toInt());
      _wheel = 0;
    });
  }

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

  Future<void> _openEditor(DateTime start, [Duration? length]) =>
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => EventEditorPage(start: start, length: length),
        ),
      );

  Future<void> _openEvent(CalendarEvent event) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => event.pending
          ? InvitationPage(
              uid: event.providerId.substring(pendingPrefix.length),
            )
          : EventDetailPage(event: event),
    ),
  );

  Future<void> _search() async {
    final found = await Navigator.of(context).push<CalendarEvent>(
      MaterialPageRoute(builder: (_) => const SearchPage()),
    );
    if (found != null && mounted) {
      _go(context.dayFrame.dayOf(found.startUtc), CalendarView.day);
    }
  }

  void _today() => _go(context.dayFrame.dayOf(AppScope.of(context).nowUtc()));

  void _newEvent() => _openEditor(_nextHour(AppScope.of(context).nowUtc()));

  /// Page Up and Page Down page the dates, Home goes to today, and the
  /// language's own letters stand for today, each view and a new event.
  Map<ShortcutActivator, VoidCallback> _keys(AppLocalizations l) => {
    const SingleActivator(LogicalKeyboardKey.pageUp): () => _step(-1),
    const SingleActivator(LogicalKeyboardKey.pageDown): () => _step(1),
    const SingleActivator(LogicalKeyboardKey.home): _today,
    const SingleActivator(LogicalKeyboardKey.keyF, control: true): _search,
    CharacterActivator(l.keyToday): _today,
    CharacterActivator(l.keyDay): () => _go(_anchor!, CalendarView.day),
    CharacterActivator(l.keyWeek): () => _go(_anchor!, CalendarView.week),
    CharacterActivator(l.keyMonth): () => _go(_anchor!, CalendarView.month),
    CharacterActivator(l.keyAgenda): () => _go(_anchor!, CalendarView.agenda),
    CharacterActivator(l.keyNewEvent): _newEvent,
    const CharacterActivator('?'): () => showShortcutsDialog(context),
  };

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final switcher = SegmentedButton<CalendarView>(
      key: _switcherKey,
      showSelectedIcon: false,
      segments: [
        for (final (view, label, key) in [
          (CalendarView.day, l.viewDay, l.keyDay),
          (CalendarView.week, l.viewWeek, l.keyWeek),
          (CalendarView.month, l.viewMonth, l.keyMonth),
          (CalendarView.agenda, l.viewAgenda, l.keyAgenda),
        ])
          ButtonSegment(
            value: view,
            label: Text(label),
            tooltip: l.withKey(label, key.toUpperCase()),
          ),
      ],
      selected: {_view},
      onSelectionChanged: (s) => _go(_anchor!, s.single),
    );

    return CallbackShortcuts(
      bindings: _keys(l),
      child: Focus(autofocus: true, child: _scaffold(context, switcher)),
    );
  }

  /// Moves the view switcher into the title row, centred on the window,
  /// when it fits there between the title and the toolbar's buttons, which
  /// saves a row; otherwise it gets a row of its own.
  void _place() {
    if (!mounted) return;
    RenderBox? box(GlobalKey key) =>
        key.currentContext?.findRenderObject() as RenderBox?;
    final (switcher, title, actions) = (
      box(_switcherKey),
      box(_titleKey),
      box(_actionsKey),
    );
    if (switcher == null || title == null || actions == null) return;
    const gap = 16.0;
    final centre = MediaQuery.sizeOf(context).width / 2;
    final half = switcher.size.width / 2;
    final titleEnd =
        title.localToGlobal(Offset.zero).dx +
        title.getMaxIntrinsicWidth(double.infinity);
    final fits =
        centre - half >= titleEnd + gap &&
        centre + half <= actions.localToGlobal(Offset.zero).dx - gap;
    if (fits != _switcherInTitle) setState(() => _switcherInTitle = fits);
  }

  Widget _scaffold(BuildContext context, Widget switcher) {
    final scope = AppScope.of(context);
    final l = context.l10n;
    final now = scope.nowUtc();
    final theme = Theme.of(context);
    final phone = context.isPhone;
    void openPage(Widget page) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

    final wide = !phone && _switcherInTitle;
    if (!phone) WidgetsBinding.instance.addPostFrameCallback((_) => _place());

    return Scaffold(
      appBar: AppBar(
        notificationPredicate: (_) => false,
        title: Column(
          key: _titleKey,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in [
              Text(_title(context)),
              DefaultTextStyle.merge(
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                child: ListenableBuilder(
                  listenable: scope.store,
                  builder: (context, _) => LongWait(
                    waiting: scope.store.loading,
                    notice: Text(l.updating),
                    child: Text(
                      context.showLocalTime
                          ? l.nowLine(
                              formatClock(now),
                              localLabel(context, now, scope.deviceZone),
                            )
                          : l.nowUtc(formatClock(now)),
                    ),
                  ),
                ),
              ),
            ])
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: line,
              ),
          ],
        ),
        actions: [
          if (!phone)
            IconButton(
              key: _actionsKey,
              tooltip: l.withKey(l.previous, l.keyPageUp),
              icon: const Icon(Icons.chevron_left),
              onPressed: () => _step(-1),
            ),
          IconButton(
            tooltip: l.withKey(l.search, l.keySearch),
            icon: const Icon(Icons.search),
            onPressed: _search,
          ),
          Tooltip(
            message: l.withKey(l.today, l.keyToday.toUpperCase()),
            child: TextButton(onPressed: _today, child: Text(l.today)),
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
              tooltip: l.withKey(l.next, l.keyPageDown),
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
                  Listener(
                    onPointerDown: (event) {
                      if (_touches.isEmpty) _pinched = false;
                      _touches.add(event.pointer);
                      if (_touches.length > 1) _pinched = true;
                    },
                    onPointerUp: (event) => _touches.remove(event.pointer),
                    onPointerCancel: (event) => _touches.remove(event.pointer),
                    onPointerSignal: _wheeled,
                    child: GestureDetector(
                      onHorizontalDragEnd: _view == CalendarView.month
                          ? null
                          : _swiped,
                      onVerticalDragEnd: _view == CalendarView.month
                          ? _swiped
                          : null,
                      child: _body([
                        for (final e in scope.store.events)
                          if (scope.settings.shows(e.accountId, e.calendarId))
                            e,
                      ]),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        tooltip: l.withKey(l.newEvent, l.keyNewEvent.toUpperCase()),
        onPressed: _newEvent,
        icon: const Icon(Icons.add),
        label: Text(l.newEvent),
      ),
    );
  }

  Widget _body(List<CalendarEvent> events) {
    final (from, to) = _range;
    final days = [for (var d = from; d.isBefore(to); d = addDays(d, 1)) d];
    final hideWeekends =
        _view == CalendarView.week &&
        !AppScope.of(context).settings.showWeekends;
    bool hidden(DateTime day) => hideWeekends && day.weekday > DateTime.friday;
    return switch (_view) {
      CalendarView.day || CalendarView.week => TimeGrid(
        days: [
          for (final d in days)
            if (!hidden(d)) d,
        ],
        hiddenDays: [
          for (final d in days)
            if (hidden(d)) d,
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
