// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:http/http.dart' as http;

import '../ical/expand.dart';
import '../ical/ical.dart';
import '../model/calendar.dart';
import '../model/calendar_color.dart';
import '../model/calendar_event.dart';
import '../model/calendar_provider.dart';

/// A calendar subscribed to by URL: an iCalendar feed (`webcal://` or
/// `https://`), read-only, with its series expanded on the device. The feed
/// is fetched again once it is older than its own `REFRESH-INTERVAL` or
/// `X-PUBLISHED-TTL`, an hour when it names neither, and never more often
/// than every 15 minutes; an unchanged feed is answered with 304.
///
/// Event ids are the URI-encoded UID, with `@<RECURRENCE-ID in UTC>` added
/// for an occurrence of a series.
class SubscribedCalendarProvider implements CalendarProvider {
  SubscribedCalendarProvider({
    required String url,
    http.Client? httpClient,
    DateTime Function()? now,
  }) : url = feedUrl(url),
       _http = httpClient ?? http.Client(),
       _now = now ?? DateTime.now;

  /// [address] as it is fetched: `webcal://` read as `https://`.
  static Uri feedUrl(String address) {
    final uri = Uri.parse(address.trim());
    return uri.scheme.toLowerCase() == 'webcal'
        ? uri.replace(scheme: 'https')
        : uri;
  }

  final Uri url;
  final http.Client _http;
  final DateTime Function() _now;

  _Feed? _feed;
  Future<_Feed>? _fetching;

  @override
  String get accountId => url.toString();

  /// Fetches the feed now, failing when the address holds no calendar.
  Future<void> verify() => refresh();

  /// Fetches the feed now.
  Future<void> refresh() async {
    await (_fetching ??= _fetch().whenComplete(() => _fetching = null));
  }

  @override
  Future<List<Calendar>> listCalendars() async {
    final feed = await _current();
    return [
      Calendar(
        id: accountId,
        accountId: accountId,
        name: feed.calendar.text('X-WR-CALNAME') ?? url.host,
        writable: false,
        canInvite: false,
        color: parseCalendarColor(
          feed.calendar.text('X-APPLE-CALENDAR-COLOR') ??
              feed.calendar.text('COLOR'),
        ),
      ),
    ];
  }

  @override
  Future<List<CalendarEvent>> listEvents(
    DateTime fromUtc,
    DateTime toUtc,
  ) async {
    final feed = await _current();
    return [
      for (final o in expandEvents(feed.calendar, fromUtc, toUtc))
        if (o.event.text('STATUS')?.toUpperCase() != 'CANCELLED') _event(o),
    ];
  }

  @override
  Future<CalendarEvent> getEvent(String id) async {
    final at = id.lastIndexOf('@');
    final uid = Uri.decodeComponent(at < 0 ? id : id.substring(0, at));
    final rid = at < 0
        ? null
        : icalInstant(
            IcalProperty('RECURRENCE-ID', const {}, id.substring(at + 1)),
            IcalComponent('VCALENDAR'),
          );
    final feed = await _current();
    final events = [
      for (final e in feed.calendar.components)
        if (e.name == 'VEVENT' && e.text('UID') == uid) e,
    ];
    if (events.isEmpty) throw const ProviderException(404, 'No such event');
    final around =
        rid ?? icalInstant(events.first.property('DTSTART')!, feed.calendar);
    final match = expandEvents(
      IcalComponent('VCALENDAR')
        ..properties.addAll(feed.calendar.properties)
        ..components.addAll([
          for (final c in feed.calendar.components)
            if (c.name != 'VEVENT' || c.text('UID') == uid) c,
        ]),
      around.subtract(const Duration(days: 400)),
      around.add(const Duration(days: 400)),
    ).where((o) => o.recurrenceId == rid).firstOrNull;
    if (match == null) throw const ProviderException(404, 'No such event');
    return _event(match);
  }

  @override
  Future<CalendarEvent> createEvent(NewEvent event) => _readOnly();

  @override
  Future<CalendarEvent> updateEvent(String id, EventContent content) =>
      _readOnly();

  @override
  Future<void> respond(String id, Response response) => _readOnly();

  @override
  Future<void> cancelEvent(String id) => _readOnly();

  @override
  Future<void> cancelOccurrence(String seriesId, DateTime occurrenceStartUtc) =>
      _readOnly();

  Future<Never> _readOnly() async =>
      throw const ProviderException(405, 'A subscribed calendar is read-only');

  CalendarEvent _event(Occurrence o) {
    final e = o.event;
    final uid = Uri.encodeComponent(e.text('UID') ?? '');
    final rid = o.recurrenceId;
    final description = readDescription(
      e.text('DESCRIPTION'),
      link: e.property('URL')?.value,
    );
    return CalendarEvent(
      providerId: rid == null ? uid : '$uid@${icalUtc(rid)}',
      accountId: accountId,
      calendarId: accountId,
      seriesId: rid == null ? null : uid,
      uid: e.text('UID'),
      recurrenceId: rid,
      title: e.text('SUMMARY') ?? '',
      startUtc: o.startUtc,
      endUtc: o.endUtc,
      allDay: isIcalDate(e.property('DTSTART')!),
      organizerEmail: switch (e.property('ORGANIZER')) {
        final organizer? => icalAddress(organizer),
        null => null,
      },
      userIsOrganizer: false,
      canRespond: false,
      location: e.text('LOCATION'),
      onlineMeetingUrl: description.link,
      notes: description.notes,
    );
  }

  /// The feed, fetched again when it has grown older than its interval.
  Future<_Feed> _current() async {
    final feed = _feed;
    if (feed != null && _now().difference(feed.fetched) < feed.interval) {
      return feed;
    }
    return _fetching ??= _fetch().whenComplete(() => _fetching = null);
  }

  Future<_Feed> _fetch() async {
    final previous = _feed;
    final response = await _http.get(
      url,
      headers: {
        'accept': 'text/calendar',
        'if-none-match': ?previous?.etag,
        'if-modified-since': ?previous?.lastModified,
      },
    );
    if (response.statusCode == 304 && previous != null) {
      return _feed = previous.fetchedAgain(_now());
    }
    if (response.statusCode != 200) {
      throw ProviderException(
        response.statusCode,
        response.reasonPhrase ?? 'The feed could not be fetched',
      );
    }
    final IcalComponent calendar;
    try {
      calendar = IcalComponent.parse(response.body);
    } on FormatException {
      throw const ProviderException(422, 'This address holds no calendar');
    }
    if (calendar.name != 'VCALENDAR') {
      throw const ProviderException(422, 'This address holds no calendar');
    }
    return _feed = _Feed(
      calendar,
      fetched: _now(),
      etag: response.headers['etag'],
      lastModified: response.headers['last-modified'],
    );
  }
}

final class _Feed {
  _Feed(this.calendar, {required this.fetched, this.etag, this.lastModified});

  final IcalComponent calendar;
  final DateTime fetched;
  final String? etag, lastModified;

  _Feed fetchedAgain(DateTime at) =>
      _Feed(calendar, fetched: at, etag: etag, lastModified: lastModified);

  /// How long the feed is kept before it is fetched again.
  Duration get interval {
    final named =
        calendar.property('REFRESH-INTERVAL') ??
        calendar.property('X-PUBLISHED-TTL');
    Duration? asked;
    if (named != null) {
      try {
        asked = icalDuration(named.value);
      } on FormatException {
        asked = null;
      }
    }
    final interval = asked ?? const Duration(hours: 1);
    return interval < const Duration(minutes: 15)
        ? const Duration(minutes: 15)
        : interval;
  }
}
