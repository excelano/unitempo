// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/foundation.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// The events of every connected account for the range on screen, held in
/// memory only.
class CalendarStore extends ChangeNotifier {
  CalendarStore(this.providers);

  final List<CalendarProvider> providers;

  List<Calendar> _calendars = const [];
  List<CalendarEvent> _events = const [];
  DateTime? _fromUtc, _toUtc;

  List<Calendar> get calendars => _calendars;
  List<Calendar> get writableCalendars => [
    for (final c in _calendars)
      if (c.writable) c,
  ];
  List<CalendarEvent> get events => _events;

  Calendar? calendar(String id) =>
      _calendars.where((c) => c.id == id).firstOrNull;

  Future<void> show(DateTime fromUtc, DateTime toUtc) async {
    _fromUtc = fromUtc;
    _toUtc = toUtc;
    await _reload();
  }

  /// Events overlapping [fromUtc, toUtc), fetched from the providers.
  Future<List<CalendarEvent>> fetch(DateTime fromUtc, DateTime toUtc) async {
    final lists = await Future.wait([
      for (final p in providers) p.listEvents(fromUtc, toUtc),
    ]);
    return [for (final l in lists) ...l]
      ..sort((a, b) => a.startUtc.compareTo(b.startUtc));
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

  Future<CalendarEvent> refresh(CalendarEvent event) async {
    final fresh = await _provider(event).getEvent(event.providerId);
    await _reload();
    return fresh;
  }

  Future<void> cancel(CalendarEvent event) async {
    await _provider(event).cancelEvent(event.providerId);
    await _reload();
  }

  Future<void> cancelSeries(CalendarEvent occurrence) async {
    await _provider(occurrence).cancelEvent(occurrence.seriesId!);
    await _reload();
  }

  Future<void> cancelOccurrence(CalendarEvent occurrence) async {
    await _provider(occurrence)
        .cancelOccurrence(occurrence.seriesId!, occurrence.startUtc);
    await _reload();
  }

  Future<void> _reload() async {
    final calendars = await Future.wait([
      for (final p in providers) p.listCalendars(),
    ]);
    _calendars = [for (final l in calendars) ...l];
    if (_fromUtc != null) _events = await fetch(_fromUtc!, _toUtc!);
    notifyListeners();
  }

  CalendarProvider _provider(CalendarEvent event) =>
      providers.firstWhere((p) => p.accountId == event.accountId);

  CalendarProvider _providerOfCalendar(String calendarId) => providers
      .firstWhere((p) => p.accountId == calendar(calendarId)!.accountId);
}
