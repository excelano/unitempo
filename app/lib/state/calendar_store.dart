// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/foundation.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../accounts/accounts.dart';
import 'kept_list.dart';

/// The events of every connected account for the range on screen, held in
/// memory only.
/// How far before and after now a search reaches.
const _searchReach = Duration(days: 365);

class CalendarStore extends ChangeNotifier {
  CalendarStore(
    this._providers, {
    SendMail? sendMail,
    KeptList? mailedAnswers,
    this.readTimeout = const Duration(seconds: 30),
  }) : _sendMail = sendMail ?? sendAndKeep,
       _mailedAnswers = mailedAnswers ?? MemoryKeptList();

  /// How long an account may take to answer a reload before it counts as
  /// a read error.
  final Duration readTimeout;

  final SendMail _sendMail;

  /// Answers mailed whose keeping has not yet succeeded.
  final KeptList _mailedAnswers;

  List<CalendarProvider> _providers;
  List<Calendar> _calendars = const [];
  List<CalendarEvent> _events = const [];
  Map<String, Object> _errors = const {};
  _Range? _shown;
  List<_Range> _neighbours = const [];

  /// Each account's last answer for its calendars, by account id.
  final _calendarsOf = <String, List<Calendar>>{};

  /// The calendar reads under way, by account id.
  final _listing = <String, Future<List<Calendar>>>{};

  /// The events read for each range, by range and account id.
  final _ranges = <_Range, Map<String, List<CalendarEvent>>>{};

  /// The event reads under way, by account id and range.
  final _reading = <(String, _Range), Future<List<CalendarEvent>>>{};

  List<Calendar> get calendars => _calendars;
  List<Calendar> get writableCalendars => [
    for (final c in _calendars)
      if (c.writable) c,
  ];

  /// True while an account is still reading the range shown.
  bool get loading => switch (_shown) {
    final shown? => _providers.any(
      (p) => _reading.containsKey((p.accountId, shown)),
    ),
    null => false,
  };

  List<CalendarEvent> _pending = const [];

  Map<String, List<MailedAnswer>> _answers = const {};

  /// The events in the range on screen, with the pending invitations and
  /// the answers that came by mail.
  List<CalendarEvent> get events {
    final events = _answers.isEmpty ? _events : _events.map(_answered).toList();
    return switch (_shown) {
      (final from, final to)? when _pending.isNotEmpty => _sorted([
        ...events,
        for (final p in _pending)
          if (p.endUtc.isAfter(from) && p.startUtc.isBefore(to)) p,
      ]),
      _ => events,
    };
  }

  /// Writable calendars that can keep the copy of an invitation received
  /// by mail.
  List<Calendar> get copyCalendars => [
    for (final c in writableCalendars)
      if (_providers.any(
        (p) => p.accountId == c.accountId && p is KeepsInvitationCopies,
      ))
        c,
  ];

  /// Shows [pending] invitations among the events.
  void showPending(List<CalendarEvent> pending) {
    _pending = pending;
    notifyListeners();
  }

  /// Shows [answers], read from the inboxes, on the user's meetings
  /// (SPEC §7.6).
  void showAnswers(List<MailedAnswer> answers) {
    _answers = {};
    for (final a in answers) {
      (_answers[a.uid] ??= []).add(a);
    }
    notifyListeners();
  }

  CalendarEvent _answered(CalendarEvent event) => switch (event.uid) {
    final uid? when _answers.containsKey(uid) => withMailedAnswers(
      event,
      _answers[uid]!,
    ),
    _ => event,
  };

  /// True when the calendars come from more than one account.
  bool get manyAccounts => {for (final c in _calendars) c.accountId}.length > 1;

  /// The last read failure of each account that failed, by account id.
  Map<String, Object> get errors => _errors;

  Calendar? calendar(String id) =>
      _calendars.where((c) => c.id == id).firstOrNull;

  Future<void> useProviders(List<CalendarProvider> providers) {
    _providers = providers;
    return _reload();
  }

  /// Shows the events in [fromUtc, toUtc): those read before at once,
  /// and each account's new answer as it arrives. The [neighbours] an
  /// account has no events for are read alongside, so paging to one finds
  /// them there.
  Future<void> show(
    DateTime fromUtc,
    DateTime toUtc, {
    List<(DateTime, DateTime)> neighbours = const [],
  }) {
    _shown = (fromUtc, toUtc);
    _neighbours = neighbours;
    return _readShown(full: false);
  }

  /// Events overlapping [fromUtc, toUtc), fetched from the providers that
  /// answer.
  Future<List<CalendarEvent>> fetch(DateTime fromUtc, DateTime toUtc) async {
    final lists = await Future.wait([
      for (final p in _providers)
        p.listEvents(fromUtc, toUtc).catchError((_) => <CalendarEvent>[]),
    ]);
    return _sorted([for (final l in lists) ...l.map(_answered)]);
  }

  Future<void> create(NewEvent event) async {
    await _providerOfCalendar(event.calendarId).createEvent(event);
    await _reload();
  }

  Future<void> update(CalendarEvent event, EventContent content) async {
    await _provider(event).updateEvent(event.providerId, content);
    await _reload();
  }

  bool editsSeries(CalendarEvent occurrence) =>
      occurrence.seriesId != null &&
      occurrence.userIsOrganizer &&
      _provider(occurrence) is EditsSeries;

  bool keepsCancelled(CalendarEvent occurrence) =>
      (_provider(occurrence) as EditsSeries).keepsCancelledOnRetime;

  Future<SeriesRule> seriesRule(CalendarEvent occurrence) =>
      (_provider(occurrence) as EditsSeries).seriesRule(
        occurrence.seriesId!,
        atUtc: occurrence.startUtc,
      );

  Future<void> updateSeries(
    CalendarEvent occurrence,
    SeriesEdit edit, {
    required SeriesRule before,
  }) async {
    final provider = _provider(occurrence);
    final series = provider as EditsSeries;
    final seriesId = occurrence.seriesId!;
    await series.updateSeries(seriesId, edit);
    try {
      if (!edit.retimed) return;
      final kept = cancelledAfterRetime(
        before.cancelled,
        rule: edit.recurrence ?? before.recurrence,
        oldStartUtc: before.startUtc,
        newStartUtc: edit.content.startUtc,
      );
      if (kept.isEmpty) return;
      final after = await series.seriesRule(
        seriesId,
        atUtc: occurrence.startUtc,
      );
      (Object, StackTrace)? failure;
      for (final at in kept) {
        if (after.cancelled.contains(at)) continue;
        try {
          await provider.cancelOccurrence(seriesId, at);
        } catch (e, stack) {
          failure ??= (e, stack);
        }
      }
      if (failure case (final e, final stack)) {
        Error.throwWithStackTrace(e, stack);
      }
    } finally {
      await _reload();
    }
  }

  /// Events a year either side of [around] whose titles contain [query],
  /// ignoring case, soonest first, with the accounts that could not be
  /// searched. Every account lists the range and its titles are matched
  /// here, so a match is the same substring on every service.
  Future<({List<CalendarEvent> events, List<String> failed})> search(
    String query, {
    required DateTime around,
  }) async {
    final from = around.subtract(_searchReach);
    final to = around.add(_searchReach);
    final needle = query.trim().toLowerCase();
    final failed = <String>[];
    final lists = await Future.wait([
      for (final p in _providers)
        p.listEvents(from, to).catchError((Object _) {
          failed.add(p.accountId);
          return <CalendarEvent>[];
        }),
    ]);
    return (
      events: _sorted([
        for (final l in lists)
          for (final e in l)
            if (e.title.toLowerCase().contains(needle)) _answered(e),
      ]),
      failed: failed,
    );
  }

  /// Whether moving [event] to [toCalendarId] keeps it as the same event,
  /// which its attendees get as an update naming the new calendar as the
  /// organizer. Otherwise a move makes the event anew in the other calendar
  /// and cancels it in its own.
  bool movesAsItself(CalendarEvent event, String toCalendarId) =>
      calendar(toCalendarId)?.accountId == event.accountId &&
      _provider(event) is MovesEvents;

  /// Whether the whole series of [occurrence] can move to [toCalendarId]:
  /// only as itself, within an account whose service moves events.
  bool movesSeries(CalendarEvent occurrence, String toCalendarId) =>
      occurrence.seriesId != null && movesAsItself(occurrence, toCalendarId);

  /// Saves [content] on [event] and moves it to [toCalendarId]: as itself
  /// where [movesAsItself], or else made anew there before it is cancelled
  /// in its own calendar.
  Future<void> move(
    CalendarEvent event,
    String toCalendarId,
    EventContent content,
  ) async {
    final source = _provider(event);
    if (movesAsItself(event, toCalendarId)) {
      await source.updateEvent(event.providerId, content);
      await (source as MovesEvents).moveEvent(event.providerId, toCalendarId);
    } else {
      await _providerOfCalendar(toCalendarId)
          .createEvent(NewEvent(calendarId: toCalendarId, content: content));
      await source.cancelEvent(event.providerId);
    }
    await _reload();
  }

  /// Moves the whole series of [occurrence] to [toCalendarId], where
  /// [movesSeries].
  Future<void> moveSeries(CalendarEvent occurrence, String toCalendarId) async {
    await (_provider(occurrence) as MovesEvents).moveEvent(
      occurrence.seriesId!,
      toCalendarId,
    );
    await _reload();
  }

  Future<void> respond(CalendarEvent event, Response response) async {
    await _provider(event).respond(event.providerId, response);
    await _reload();
  }

  /// Sends the answer [message] from [account], then [keep]s it. When
  /// keeping failed, a retry with the same answer does not mail it again.
  Future<void> mailAnswer(
    MailMessage message,
    MailAccount account,
    String password, {
    required Future<void> Function() keep,
  }) async {
    final key = _answerKey(message);
    if (!(await _mailedAnswers.read()).contains(key)) {
      await _sendMail(message, account, password);
      await _mailedAnswers.write([...await _mailedAnswers.read(), key]);
    }
    try {
      await keep();
    } on Object catch (e) {
      throw AnswerNotSaved(e);
    }
    await _mailedAnswers.write([
      for (final k in await _mailedAnswers.read())
        if (k != key) k,
    ]);
  }

  /// The copy of [invitation]'s event in any calendar, and its keeper.
  Future<(KeepsInvitationCopies, CopyRef)?> findCopy(
    ReceivedInvitation invitation,
  ) async {
    for (final p in _providers.whereType<KeepsInvitationCopies>()) {
      if (await p.findCopy(invitation) case final copy?) return (p, copy);
    }
    return null;
  }

  /// The event with [uid] in a Google or Microsoft account that was
  /// invited to it and received the invitation itself. An account of the
  /// user's that organizes it does not count: the invitation went to
  /// another address, which still answers.
  Future<CalendarEvent?> findInvitation(
    String uid, {
    DateTime? occurrence,
  }) async {
    for (final p in _providers.whereType<FindsInvitations>()) {
      final event = await p.findInvitation(uid, occurrence: occurrence);
      if (event != null && event.isInvitation) return event;
    }
    return null;
  }

  /// The addresses of the accounts that receive their own invitations.
  List<String> get invitationAddresses => [
    for (final p in _providers)
      if (p is FindsInvitations) p.accountId.toLowerCase(),
  ];

  Future<void> saveCopy(
    String calendarId,
    ReceivedInvitation invitation,
    Response response,
    String attendee,
  ) async {
    await (_providerOfCalendar(calendarId) as KeepsInvitationCopies).saveCopy(
      calendarId,
      invitation,
      response,
      attendee,
    );
    await _reload();
  }

  /// Adds [events] from an event file to [calendarId]; returns how many were
  /// added, those the calendar already holds or refuses not counting. When
  /// none was added and one failed, the first failure is thrown.
  Future<int> addEvents(
    String calendarId,
    List<ReceivedInvitation> events,
  ) async {
    final keeper = _providerOfCalendar(calendarId) as KeepsInvitationCopies;
    var added = 0;
    Object? firstFailure;
    for (final event in events) {
      try {
        await keeper.addEvent(calendarId, event);
        added++;
      } on ProviderException catch (e) {
        if (e.statusCode != 412) firstFailure ??= e;
      } on Object catch (e) {
        firstFailure ??= e;
      }
    }
    await _reload();
    if (added == 0 && firstFailure != null) throw firstFailure;
    return added;
  }

  Future<void> reload() => _reload();

  /// What answering [invitation] by mail needs to know.
  Future<MailInvitation> mailInvitation(CalendarEvent invitation) =>
      (_provider(invitation) as AnswersByMail).mailInvitation(
        invitation.providerId,
      );

  /// Sends [message] from [account], then keeps the answer on the
  /// invitation's copy.
  Future<void> answerByMail(
    CalendarEvent invitation,
    Response response,
    MailMessage message,
    MailAccount account,
    String password,
  ) async {
    await mailAnswer(
      message,
      account,
      password,
      keep: () => (_provider(invitation) as AnswersByMail).saveAnswer(
        invitation.providerId,
        response,
      ),
    );
    await _reload();
  }

  /// The series [occurrence] belongs to.
  Future<CalendarEvent> series(CalendarEvent occurrence) async =>
      _answered(await _provider(occurrence).getEvent(occurrence.seriesId!));

  Future<CalendarEvent> refresh(CalendarEvent event) async =>
      _answered(await _provider(event).getEvent(event.providerId));

  Future<void> cancel(CalendarEvent event) async {
    await _provider(event).cancelEvent(event.providerId);
    await _reload();
  }

  Future<void> cancelSeries(CalendarEvent occurrence) async {
    await _provider(occurrence).cancelEvent(occurrence.seriesId!);
    await _reload();
  }

  /// Cancels [occurrence] by its original start, which a moved occurrence
  /// keeps as its RECURRENCE-ID.
  Future<void> cancelOccurrence(CalendarEvent occurrence) async {
    await _provider(occurrence).cancelOccurrence(
      occurrence.seriesId!,
      occurrence.recurrenceId ?? occurrence.startUtc,
    );
    await _reload();
  }

  /// Reads every account's calendars and the range shown again, and
  /// forgets the other ranges, which the reads before may have left stale.
  Future<void> _reload() {
    _ranges.removeWhere((range, _) => range != _shown);
    _reading.removeWhere((key, _) => key.$2 != _shown);
    return _readShown(full: true);
  }

  /// Reads the range shown from every account: anew when [full], with the
  /// calendars, or else sharing a read under way. Each account's answer is
  /// shown as it arrives; one that does not answer within the time limit,
  /// or fails, is listed in [errors] and shows what it answered before.
  Future<void> _readShown({required bool full}) async {
    final providers = _providers;
    final accounts = {for (final p in providers) p.accountId};
    _calendarsOf.removeWhere((account, _) => !accounts.contains(account));
    _errors = {
      for (final MapEntry(:key, :value) in _errors.entries)
        if (accounts.contains(key)) key: value,
    };
    final reads = [for (final p in providers) _readAccount(p, full: full)];
    _showRead();
    await Future.wait(reads);
  }

  Future<void> _readAccount(
    CalendarProvider provider, {
    required bool full,
  }) async {
    final account = provider.accountId;
    final shown = _shown;
    final read = Future.wait([
      if (full || !_calendarsOf.containsKey(account))
        _listCalendars(provider, fresh: full),
      if (shown != null) _readEvents(provider, shown, fresh: full),
    ]);
    for (final range in _neighbours) {
      if (_ranges[range]?.containsKey(account) != true &&
          !_reading.containsKey((account, range))) {
        _readEvents(provider, range, fresh: false).ignore();
      }
    }
    Object? error;
    try {
      await read;
    } on Object catch (e) {
      error = e;
    }
    if (shown != _shown || !_providers.contains(provider)) return;
    _errors = {
      for (final MapEntry(:key, :value) in _errors.entries)
        if (key != account) key: value,
      account: ?error,
    };
    _showRead();
  }

  /// [provider]'s calendars, from a read under way unless [fresh]. The
  /// newest read is kept.
  Future<List<Calendar>> _listCalendars(
    CalendarProvider provider, {
    required bool fresh,
  }) {
    final account = provider.accountId;
    final underWay = fresh ? null : _listing[account];
    if (underWay != null) return underWay;
    final listing = _timed(provider.listCalendars());
    _listing[account] = listing;
    return _settled(_listing, account, listing, (calendars) {
      _calendarsOf[account] = calendars;
    });
  }

  /// [provider]'s events in [range], from a read under way unless
  /// [fresh]. The newest read of a range is kept for it.
  Future<List<CalendarEvent>> _readEvents(
    CalendarProvider provider,
    _Range range, {
    required bool fresh,
  }) {
    final key = (provider.accountId, range);
    final underWay = fresh ? null : _reading[key];
    if (underWay != null) return underWay;
    final reading = _timed(provider.listEvents(range.$1, range.$2));
    _reading[key] = reading;
    return _settled(_reading, key, reading, (events) {
      (_ranges[range] ??= {})[provider.accountId] = events;
    });
  }

  /// [read], once it settles no longer under way in [underWay] at [key],
  /// and [keep]ing its answer while it is still the newest there.
  Future<T> _settled<K, T>(
    Map<K, Future<T>> underWay,
    K key,
    Future<T> read,
    void Function(T answer) keep,
  ) => read.then(
    (answer) {
      if (identical(underWay[key], read)) {
        underWay.remove(key);
        keep(answer);
      }
      return answer;
    },
    onError: (Object error, StackTrace stack) {
      if (identical(underWay[key], read)) underWay.remove(key);
      Error.throwWithStackTrace(error, stack);
    },
  );

  Future<T> _timed<T>(Future<T> read) =>
      read.timeout(readTimeout, onTimeout: () => throw const ReadTimedOut());

  /// Shows the calendars and the events of the range shown as read so far.
  void _showRead() {
    final events = _ranges[_shown] ?? const {};
    _calendars = [for (final p in _providers) ...?_calendarsOf[p.accountId]];
    _events = _sorted([for (final p in _providers) ...?events[p.accountId]]);
    notifyListeners();
  }

  CalendarProvider _provider(CalendarEvent event) =>
      _providers.firstWhere((p) => p.accountId == event.accountId);

  CalendarProvider _providerOfCalendar(String calendarId) => _providers
      .firstWhere((p) => p.accountId == calendar(calendarId)!.accountId);
}

/// An account that did not answer a reload within the store's time limit.
class ReadTimedOut implements Exception {
  const ReadTimedOut();
}

/// A span of time as (start, end), its end not part of it.
typedef _Range = (DateTime, DateTime);

List<CalendarEvent> _sorted(List<CalendarEvent> events) =>
    events..sort((a, b) => a.startUtc.compareTo(b.startUtc));

/// The answer [message] carries, the same on every try: its addresses and
/// its iCalendar part without the DTSTAMP of the moment it was made.
String _answerKey(MailMessage message) => [
  message.from,
  message.to,
  for (final line in (message.calendar ?? '').split(RegExp(r'\r?\n')))
    if (!line.startsWith('DTSTAMP')) line,
].join('\n');

/// An answer that was mailed, whose keeping in the calendar then failed
/// with [cause].
final class AnswerNotSaved implements Exception {
  const AnswerNotSaved(this.cause);

  final Object cause;

  @override
  String toString() => 'AnswerNotSaved: $cause';
}
