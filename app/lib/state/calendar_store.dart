// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/foundation.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../accounts/accounts.dart';

/// The events of every connected account for the range on screen, held in
/// memory only.
class CalendarStore extends ChangeNotifier {
  CalendarStore(
    this._providers, {
    SendMail? sendMail,
    this.readTimeout = const Duration(seconds: 30),
  }) : _sendMail = sendMail ?? SmtpSender().send;

  /// How long an account may take to answer a reload before it counts as
  /// a read error.
  final Duration readTimeout;

  final SendMail _sendMail;

  /// Answers mailed whose keeping has not yet succeeded.
  final _mailedAnswers = <String>{};

  List<CalendarProvider> _providers;
  List<Calendar> _calendars = const [];
  List<CalendarEvent> _events = const [];
  Map<String, Object> _errors = const {};
  DateTime? _fromUtc, _toUtc;

  /// Counts reloads, so an answer overtaken by a newer reload is dropped.
  var _generation = 0;

  /// The last answer from each account: its calendars and the events in
  /// the range shown.
  final _read = <String, (List<Calendar>, List<CalendarEvent>)>{};

  List<Calendar> get calendars => _calendars;
  List<Calendar> get writableCalendars => [
    for (final c in _calendars)
      if (c.writable) c,
  ];
  List<CalendarEvent> _pending = const [];

  Map<String, List<MailedAnswer>> _answers = const {};

  /// The events in the range on screen, with the pending invitations and
  /// the answers that came by mail.
  List<CalendarEvent> get events {
    final events = _answers.isEmpty ? _events : _events.map(_answered).toList();
    return switch ((_fromUtc, _toUtc)) {
      (final from?, final to?) when _pending.isNotEmpty => _sorted([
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

  Future<void> show(DateTime fromUtc, DateTime toUtc) async {
    _fromUtc = fromUtc;
    _toUtc = toUtc;
    await _reload();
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
    if (!_mailedAnswers.contains(key)) {
      await _sendMail(message, account, password);
      _mailedAnswers.add(key);
    }
    await keep();
    _mailedAnswers.remove(key);
  }

  /// The copy of the event with [uid] in any calendar, and its keeper.
  Future<(KeepsInvitationCopies, CopyRef)?> findCopy(String uid) async {
    for (final p in _providers.whereType<KeepsInvitationCopies>()) {
      if (await p.findCopy(uid) case final copy?) return (p, copy);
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
      if (p is FindsInvitations) p.accountId,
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

  /// Reads every account again. Each account's answer is shown as it
  /// arrives; one that does not answer within the time limit, or fails,
  /// shows nothing and is listed in [errors]. An answer to a reload a newer
  /// one has overtaken is dropped.
  Future<void> _reload() async {
    final generation = ++_generation;
    final providers = _providers;
    final (from, to) = (_fromUtc, _toUtc);
    final accounts = {for (final p in providers) p.accountId};
    _read.removeWhere((account, _) => !accounts.contains(account));
    _errors = {
      for (final MapEntry(:key, :value) in _errors.entries)
        if (accounts.contains(key)) key: value,
    };
    await Future.wait([
      for (final p in providers)
        () async {
          (List<Calendar>, List<CalendarEvent>) read = (const [], const []);
          Object? error;
          try {
            read = await _readAccount(
              p,
              from,
              to,
            ).timeout(readTimeout, onTimeout: () => throw const ReadTimedOut());
          } on Object catch (e) {
            error = e;
          }
          if (generation != _generation) return;
          _read[p.accountId] = read;
          _errors = {
            for (final MapEntry(:key, :value) in _errors.entries)
              if (key != p.accountId) key: value,
            p.accountId: ?error,
          };
          _calendars = [for (final q in providers) ...?_read[q.accountId]?.$1];
          _events = _sorted([
            for (final q in providers) ...?_read[q.accountId]?.$2,
          ]);
          notifyListeners();
        }(),
    ]);
  }

  /// [provider]'s calendars, and its events from [from] to [to] when a
  /// range is shown.
  Future<(List<Calendar>, List<CalendarEvent>)> _readAccount(
    CalendarProvider provider,
    DateTime? from,
    DateTime? to,
  ) async => (
    await provider.listCalendars(),
    from != null && to != null
        ? await provider.listEvents(from, to)
        : const <CalendarEvent>[],
  );

  CalendarProvider _provider(CalendarEvent event) =>
      _providers.firstWhere((p) => p.accountId == event.accountId);

  CalendarProvider _providerOfCalendar(String calendarId) => _providers
      .firstWhere((p) => p.accountId == calendar(calendarId)!.accountId);
}

/// An account that did not answer a reload within the store's time limit.
class ReadTimedOut implements Exception {
  const ReadTimedOut();
}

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
