// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import '../ical/expand.dart';
import '../ical/ical.dart';
import '../ical/invitation.dart';
import '../mail/imip.dart';
import '../mail/mail.dart';
import '../model/calendar.dart';
import '../model/calendar_color.dart';
import '../model/calendar_event.dart';
import '../model/calendar_provider.dart';
import '../model/series.dart';
import '../time/windows_zones.dart';
import '../time/zone.dart';
import 'remembered.dart';

const _davNs = 'DAV:';
const _caldavNs = 'urn:ietf:params:xml:ns:caldav';
const _appleNs = 'http://apple.com/ns/ical/';

/// A calendar account on a CalDAV server (RFC 4791), signed in with a user
/// name and password, found from the server's address through
/// `/.well-known/caldav` (RFC 6764).
///
/// A server that schedules (RFC 6638), as iCloud does, sends invitations,
/// updates and cancellations to attendees and records the answers that
/// reach it. Some attendees' services, Microsoft's among them, send their
/// answers by mail to the organizer instead, where the server never sees
/// them, so the user's meetings carry
/// [CalendarEvent.answersByMailMayBeMissing]. A server that does not
/// schedule takes events without attendees only ([Calendar.canInvite]), and
/// cPanel's, whose invitations leave out the RRULE, takes a series without
/// attendees only ([Calendar.canInviteToSeries]).
/// Some servers that schedule send no cancellation, cPanel's among them, so
/// when [mailsCancellations], and with an [outbox] that sends from the
/// organizer's address, a meeting the user cancels is also cancelled by
/// mail to each attendee before it is removed.
/// Invitations from outside organizers are kept as copies whose user's
/// attendee is marked `SCHEDULE-AGENT=NONE`, answered by mail
/// ([CalendarEvent.answerByMail]), with the answer saved on the copy. An
/// invitation from another account on the server is answered on the event,
/// and the server tells the organizer.
///
/// Series are expanded on the device, or by the server when
/// [expandOnServer], as iCloud does reliably.
///
/// Event ids are `<calendar path, URI-encoded>/<resource name, URI-encoded>`,
/// and an occurrence of a series adds `@<its RECURRENCE-ID in UTC>`.
class CalDavCalendarProvider
    implements
        CalendarProvider,
        AnswersByMail,
        KeepsInvitationCopies,
        EditsSeries {
  CalDavCalendarProvider({
    required this.accountId,
    required String password,
    required Uri server,
    this.expandOnServer = false,
    http.Client? httpClient,
    String Function()? newUid,
    DateTime Function()? now,
    MailOutbox? outbox,
    this.mailCancellations,
    List<String> Function()? otherAddresses,
  }) : _authorization =
           'Basic ${base64.encode(utf8.encode('$accountId:$password'))}',
       _http = httpClient ?? http.Client(),
       _server = server,
       _newUid = newUid ?? _randomUid,
       _now = now ?? DateTime.now,
       _outbox = outbox,
       _otherAddresses = otherAddresses ?? (() => const []);

  /// The user name the server signs in.
  @override
  final String accountId;

  /// Whether series are expanded by the server rather than on the device.
  final bool expandOnServer;

  final String _authorization;
  final http.Client _http;
  final Uri _server;
  final String Function() _newUid;
  final DateTime Function() _now;
  final MailOutbox? _outbox;

  /// The user's addresses the server does not list, such as those of the
  /// connected mail accounts.
  final List<String> Function() _otherAddresses;

  /// The user's choice of whether a cancelled meeting is mailed to its
  /// attendees; null leaves it to [mailsCancellations].
  bool? mailCancellations;

  Future<_Account>? _account;

  /// The calendars [listCalendars] read last, which [listEvents] reuses.
  late final _calendarList = Remembered(_calendars);

  /// The attendees mailed the cancellation of a meeting, by its UID and
  /// SEQUENCE, so a retry after a failure mails only the others.
  final _cancellationsMailed = <String, Set<String>>{};

  /// Whether a meeting the user cancels is mailed to its attendees: as the
  /// user chose, or else when the server names itself cPanel, whose
  /// servers have been seen to send no cancellations.
  Future<bool> mailsCancellations() async =>
      mailCancellations ?? (await _discover()).isCpanel;

  /// Signs in and finds the calendars, so a wrong password fails here.
  Future<void> verify() => listCalendars();

  /// The account's mail addresses, as the server lists them.
  Future<List<String>> mailAddresses() async => (await _discover()).emails;

  @override
  Future<List<Calendar>> listCalendars() async => [
    for (final c in await _calendarList(fresh: true))
      Calendar(
        id: c.path,
        accountId: accountId,
        name: c.name,
        writable: c.writable,
        canInvite: (await _discover()).schedules,
        canInviteToSeries: _invitesToSeries(await _discover()),
        color: c.color,
      ),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(
    DateTime fromUtc,
    DateTime toUtc,
  ) async {
    final account = await _discover();
    final range = 'start="${icalUtc(fromUtc)}" end="${icalUtc(toUtc)}"';
    final perCalendar = await Future.wait([
      for (final calendar in await _calendarList())
        _send(
          'REPORT',
          account.home.resolve(calendar.path),
          depth: '1',
          body:
              '<?xml version="1.0" encoding="UTF-8"?>'
              '<c:calendar-query xmlns:d="DAV:" xmlns:c="$_caldavNs">'
              '<d:prop><d:getetag/><c:calendar-data>'
              '${expandOnServer ? '<c:expand $range/>' : ''}'
              '</c:calendar-data></d:prop><c:filter>'
              '<c:comp-filter name="VCALENDAR"><c:comp-filter name="VEVENT">'
              '<c:time-range $range/></c:comp-filter></c:comp-filter>'
              '</c:filter></c:calendar-query>',
        ).then(
          (response) => [
            for (final item in _multistatus(response.body))
              if (_prop(item, 'calendar-data', _caldavNs)?.innerText
                  case final String data when data.trim().isNotEmpty)
                ..._events(
                  account,
                  calendar,
                  _lastSegment(item.href),
                  data,
                  fromUtc,
                  toUtc,
                ),
          ],
        ),
    ]);
    return [for (final events in perCalendar) ...events];
  }

  @override
  Future<CalendarEvent> getEvent(String id) async {
    final ref = _Ref.parse(id);
    final account = await _discover();
    final calendar = await _calendar(ref.calendarPath);
    final (data, _) = await _get(account, ref);
    final ics = IcalComponent.parse(data);
    final events = ics.components.where((c) => c.name == 'VEVENT').toList();
    final master = events.firstWhere(
      (e) => e.property('RECURRENCE-ID') == null,
      orElse: () => events.first,
    );
    final rid = ref.recurrenceId;
    if (rid == null) {
      return _event(account, calendar, ref.resource, master, ics);
    }
    final override = _override(ics, rid);
    if (override != null) {
      return _event(
        account,
        calendar,
        ref.resource,
        override,
        ics,
        recurrenceId: rid,
      );
    }
    final (start, end) = _times(master, ics);
    return _event(
      account,
      calendar,
      ref.resource,
      master,
      ics,
      recurrenceId: rid,
      startUtc: rid,
      endUtc: rid.add(end.difference(start)),
    );
  }

  /// A server that does not schedule would send nothing to attendees, so
  /// it takes no events with them, and cPanel's would send a series as its
  /// first occurrence, so it takes no series with them.
  void _refuseInvitations(
    _Account account,
    EventContent content, {
    bool series = false,
  }) {
    if (content.attendeeEmails.isEmpty) return;
    if (!account.schedules) {
      throw const ProviderException(
        400,
        'This server does not send invitations',
      );
    }
    if (series && !_invitesToSeries(account)) {
      throw const ProviderException(
        400,
        'This server sends invitations to a series as a single meeting',
      );
    }
  }

  bool _invitesToSeries(_Account account) =>
      account.schedules && !account.isCpanel;

  @override
  Future<CalendarEvent> createEvent(NewEvent event) async {
    final account = await _discover();
    final content = event.content;
    _refuseInvitations(account, content, series: event.recurrence != null);
    final uid = _newUid();
    final resource = '$uid.ics';
    final vevent = IcalComponent('VEVENT')
      ..set('UID', uid)
      ..set('DTSTAMP', icalUtc(_now()))
      ..set('SEQUENCE', '0');
    _writeContent(vevent, content);
    if (event.recurrence case final r?) {
      vevent.set('RRULE', r.toRrule().replaceFirst('RRULE:', ''));
    }
    _writeAttendees(vevent, account, content.attendeeEmails);
    final calendar = IcalComponent('VCALENDAR')
      ..set('VERSION', '2.0')
      ..set('PRODID', '-//Excelano//Unitempo//EN')
      ..set('CALSCALE', 'GREGORIAN');
    calendar.components.add(vevent);
    await _send(
      'PUT',
      account.home.resolve(
        '${event.calendarId}${Uri.encodeComponent(resource)}',
      ),
      body: calendar.encode(),
      contentType: 'text/calendar; charset=utf-8',
      headers: {'if-none-match': '*'},
    );
    return getEvent(_Ref(event.calendarId, resource).id);
  }

  @override
  Future<CalendarEvent> updateEvent(String id, EventContent content) async {
    final ref = _Ref.parse(id);
    final account = await _discover();
    _refuseInvitations(account, content);
    final (data, etag) = await _get(account, ref);
    final ics = IcalComponent.parse(data);
    final master = _master(ics);
    final vevent = switch (ref.recurrenceId) {
      final rid? => _override(ics, rid) ?? _newOverride(ics, master, rid),
      null => master,
    };
    final times = _times(vevent, ics);
    _writeContent(vevent, content);
    vevent.removeAll('DURATION');
    _writeAttendees(vevent, account, content.attendeeEmails);
    if (_times(vevent, ics) == times) {
      vevent.set('DTSTAMP', icalUtc(_now()));
    } else {
      _bumpSequence(vevent);
    }
    await _put(account, ref, ics, etag);
    return getEvent(id);
  }

  @override
  Future<SeriesRule> seriesRule(String seriesId, {DateTime? atUtc}) async {
    final ref = _Ref.parse(seriesId);
    final account = await _discover();
    final (data, _) = await _get(account, ref);
    final ics = IcalComponent.parse(data);
    final master = _master(ics);
    final (start, end) = _times(master, ics);
    final dtstart = master.property('DTSTART')!;
    final tzid = isIcalDate(dtstart) || dtstart.value.endsWith('Z')
        ? null
        : dtstart.params['TZID'];
    final zone = switch (tzid) {
      null || 'UTC' || 'Etc/UTC' => null,
      final z when _isIanaZone(z) => z,
      final z => windowsZones[z] ?? z,
    };
    final rules = master.all('RRULE').toList();
    final overrides = ics.components.where(
      (c) => c.name == 'VEVENT' && c.property('RECURRENCE-ID') != null,
    );
    return SeriesRule(
      startUtc: start,
      endUtc: end,
      recurrence:
          rules.length == 1 &&
              master.property('RDATE') == null &&
              (zone == null || _isIanaZone(zone))
          ? writableRule(
              rules.single.value,
              firstStartUtc: start,
              zone: zone,
              nextStartUtc: atUtc,
            )
          : null,
      zone: zone,
      cancelled: {
        for (final p in master.all('EXDATE')) ..._instantsOf(p, ics),
        for (final o in overrides)
          if (_isCancelled(o)) icalInstant(o.property('RECURRENCE-ID')!, ics),
      },
      changed: {
        for (final o in overrides)
          if (!_isCancelled(o)) icalInstant(o.property('RECURRENCE-ID')!, ics),
      },
    );
  }

  @override
  Future<CalendarEvent> updateSeries(String seriesId, SeriesEdit edit) async {
    final ref = _Ref.parse(seriesId);
    final account = await _discover();
    final content = edit.content;
    if (content.attendeeEmails.isNotEmpty && !_invitesToSeries(account)) {
      _refuseInvitations(account, content, series: true);
    }
    final (data, etag) = await _get(account, ref);
    final ics = IcalComponent.parse(data);
    final master = _master(ics);
    final before = IcalComponent.parse(master.encode());
    final (oldStart, _) = _times(master, ics);
    _writeContent(master, content, times: edit.retimed);
    _writeAttendees(master, account, content.attendeeEmails);
    if (edit.retimed) {
      master.removeAll('DURATION');
      if (edit.recurrence case final r?) {
        master.set('RRULE', r.toRrule().replaceFirst('RRULE:', ''));
      }
      master.removeAll('EXDATE');
      final extraDates = [
        for (final p in master.all('RDATE')) ..._instantsOf(p, ics),
      ];
      if (extraDates.isNotEmpty) {
        final shift = content.startUtc.difference(oldStart);
        master.set(
          'RDATE',
          [for (final d in extraDates) icalUtc(d.add(shift))].join(','),
        );
      }
      ics.components.removeWhere(
        (c) => c.name == 'VEVENT' && c.property('RECURRENCE-ID') != null,
      );
      _bumpSequence(master);
    } else {
      master.set('DTSTAMP', icalUtc(_now()));
      for (final o in ics.components) {
        if (o.name != 'VEVENT' || o.property('RECURRENCE-ID') == null) continue;
        _follow(o, before, master);
      }
    }
    await _put(account, ref, ics, etag);
    return getEvent(seriesId);
  }

  void _follow(
    IcalComponent override,
    IcalComponent before,
    IcalComponent after,
  ) {
    for (final name in const ['SUMMARY', 'LOCATION', 'DESCRIPTION']) {
      if (override.property(name)?.value != before.property(name)?.value) {
        continue;
      }
      override.removeAll(name);
      if (after.property(name) case final p?) override.properties.add(p);
    }
    Set<String> addresses(IcalComponent e) => {
      for (final a in e.all('ATTENDEE')) icalAddress(a),
    };
    if (addresses(override).length == addresses(before).length &&
        addresses(override).containsAll(addresses(before))) {
      final own = {for (final a in override.all('ATTENDEE')) icalAddress(a): a};
      override
        ..removeAll('ATTENDEE')
        ..removeAll('ORGANIZER');
      if (after.property('ORGANIZER') case final o?) override.properties.add(o);
      for (final a in after.all('ATTENDEE')) {
        override.properties.add(own[icalAddress(a)] ?? a);
      }
    }
    override.set('DTSTAMP', icalUtc(_now()));
  }

  @override
  Future<MailInvitation> mailInvitation(String id) async {
    final ref = _Ref.parse(id);
    final account = await _discover();
    final (data, _) = await _get(account, ref);
    final ics = IcalComponent.parse(data);
    final rid = ref.recurrenceId;
    final vevent = (rid == null ? null : _override(ics, rid)) ?? _master(ics);
    final own = _ownAttendee(account, vevent, _otherAddresses());
    final organizer = vevent.property('ORGANIZER');
    if (own == null || organizer == null) {
      throw const ProviderException(400, 'This event is not an invitation');
    }
    return MailInvitation(
      uid: vevent.text('UID')!,
      sequence: int.tryParse(vevent.property('SEQUENCE')?.value ?? '') ?? 0,
      organizer: icalAddress(organizer),
      title: vevent.text('SUMMARY') ?? '',
      startUtc: rid ?? _times(vevent, ics).$1,
      recurrenceId: rid,
      invitedAddress: icalAddress(own),
    );
  }

  @override
  Future<void> saveAnswer(String id, Response response) =>
      _writeAnswer(id, response, (_) => true);

  /// Sets the user's answer on the event or occurrence [id] when [allowed]
  /// lets its event be answered.
  Future<void> _writeAnswer(
    String id,
    Response response,
    bool Function(IcalComponent vevent) allowed,
  ) async {
    final ref = _Ref.parse(id);
    final account = await _discover();
    final (data, etag) = await _get(account, ref);
    final ics = IcalComponent.parse(data);
    final master = _master(ics);
    var vevent = master;
    if (ref.recurrenceId case final rid?) {
      vevent = _override(ics, rid) ?? _newOverride(ics, master, rid);
    }
    final own = _ownAttendee(account, vevent, _otherAddresses());
    if (own == null) {
      throw const ProviderException(400, 'This event is not an invitation');
    }
    if (!allowed(vevent)) {
      throw const ProviderException(
        405,
        'This invitation is answered in another app',
      );
    }
    final params = Map.of(own.params)
      ..remove('RSVP')
      ..['PARTSTAT'] = switch (response) {
        Response.accepted => 'ACCEPTED',
        Response.tentative => 'TENTATIVE',
        Response.declined => 'DECLINED',
      };
    vevent.properties[vevent.properties.indexOf(own)] = IcalProperty(
      'ATTENDEE',
      params,
      own.value,
    );
    await _put(account, ref, ics, etag);
  }

  /// A copy of [master] for its occurrence at [rid], added to [ics].
  IcalComponent _newOverride(
    IcalComponent ics,
    IcalComponent master,
    DateTime rid,
  ) {
    final (start, end) = _times(master, ics);
    final override = IcalComponent.parse(master.encode())
      ..removeAll('RRULE')
      ..removeAll('RDATE')
      ..removeAll('EXDATE')
      ..removeAll('DURATION');
    final dtstart = master.property('DTSTART')!;
    override.properties.insert(0, _instantLike('RECURRENCE-ID', dtstart, rid));
    final occurrenceEnd = rid.add(end.difference(start));
    if (isIcalDate(dtstart)) {
      override
        ..removeAll('DTSTART')
        ..removeAll('DTEND');
      override.properties.addAll([
        _instantLike('DTSTART', dtstart, rid),
        _instantLike('DTEND', dtstart, occurrenceEnd),
      ]);
    } else {
      override
        ..set('DTSTART', icalUtc(rid))
        ..set('DTEND', icalUtc(occurrenceEnd));
    }
    ics.components.add(override);
    return override;
  }

  @override
  Future<CopyRef?> findCopy(ReceivedInvitation invitation) async {
    final stored = await _withUid(invitation);
    if (stored == null || _master(stored.ics).property('ORGANIZER') == null) {
      return null;
    }
    return (id: stored.ref.id, sequence: _sequence(_master(stored.ics)));
  }

  /// Writes the copy as `<UID>.ics`, in place of the invitation's event
  /// when it is already in a calendar as a plain event, so the meeting is
  /// there once and its later updates find the copy by name.
  @override
  Future<void> saveCopy(
    String calendarId,
    ReceivedInvitation invitation,
    Response response,
    String attendee,
  ) async {
    final account = await _discover();
    final copy = IcalComponent('VCALENDAR')
      ..set('VERSION', '2.0')
      ..set('PRODID', '-//Excelano//Unitempo//EN')
      ..set('CALSCALE', 'GREGORIAN');
    for (final c in invitation.calendar.components) {
      if (c.name == 'VTIMEZONE' || c.name == 'VEVENT') {
        copy.components.add(IcalComponent.parse(c.encode()));
      }
    }
    for (final vevent in copy.components.where((c) => c.name == 'VEVENT')) {
      _keepToSelf(vevent, attendee, response);
    }
    if (await _withUid(invitation) case final imported?) {
      await _send(
        'DELETE',
        account.home.resolve(imported.ref.path),
        headers: {'if-match': ?imported.etag},
      );
    }
    await _send(
      'PUT',
      account.home.resolve(_Ref(calendarId, '${invitation.uid}.ics').path),
      body: copy.encode(),
      contentType: 'text/calendar; charset=utf-8',
      headers: {'if-none-match': '*'},
    );
  }

  /// The event with [invitation]'s UID in a writable calendar, under any
  /// name: the name Unitempo gives its copies first, then the events around
  /// the invitation's time. iCloud cannot be asked for a UID: it answered a
  /// calendar-query on UID with 412 (2026-12-03).
  Future<({_Ref ref, IcalComponent ics, String? etag})?> _withUid(
    ReceivedInvitation invitation,
  ) async {
    final account = await _discover();
    final writable = [
      for (final calendar in await _calendars())
        if (calendar.writable) calendar,
    ];
    for (final calendar in writable) {
      final ref = _Ref(calendar.path, '${invitation.uid}.ics');
      try {
        final (data, etag) = await _get(account, ref);
        return (ref: ref, ics: IcalComponent.parse(data), etag: etag);
      } on ProviderException catch (e) {
        if (e.statusCode != 404) rethrow;
      }
    }
    const day = Duration(days: 1);
    final range =
        'start="${icalUtc(invitation.startUtc.subtract(day))}" '
        'end="${icalUtc(invitation.endUtc.add(day))}"';
    for (final calendar in writable) {
      final response = await _send(
        'REPORT',
        account.home.resolve(calendar.path),
        depth: '1',
        body:
            '<?xml version="1.0" encoding="UTF-8"?>'
            '<c:calendar-query xmlns:d="DAV:" xmlns:c="$_caldavNs">'
            '<d:prop><d:getetag/><c:calendar-data/></d:prop><c:filter>'
            '<c:comp-filter name="VCALENDAR"><c:comp-filter name="VEVENT">'
            '<c:time-range $range/></c:comp-filter></c:comp-filter>'
            '</c:filter></c:calendar-query>',
      );
      for (final item in _multistatus(response.body)) {
        final data = _prop(item, 'calendar-data', _caldavNs)?.innerText;
        if (data == null || data.trim().isEmpty) continue;
        final ics = IcalComponent.parse(data);
        if (ics.components.any(
          (c) => c.name == 'VEVENT' && c.text('UID') == invitation.uid,
        )) {
          return (
            ref: _Ref(calendar.path, _lastSegment(item.href)),
            ics: ics,
            etag: _prop(item, 'getetag', _davNs)?.innerText,
          );
        }
      }
    }
    return null;
  }

  @override
  Future<void> addEvent(String calendarId, ReceivedInvitation event) async {
    final account = await _discover();
    final file = IcalComponent.parse(event.encode())..removeAll('METHOD');
    for (final vevent in file.components.where((c) => c.name == 'VEVENT')) {
      for (final name in const ['ORGANIZER', 'ATTENDEE']) {
        for (final person in vevent.all(name).toList()) {
          vevent.properties[vevent.properties.indexOf(person)] = IcalProperty(
            name,
            {...person.params, 'SCHEDULE-AGENT': 'NONE'},
            person.value,
          );
        }
      }
      final start = vevent.property('DTSTART')!;
      if (vevent.property('DTEND') == null &&
          vevent.property('DURATION') == null &&
          !isIcalDate(start)) {
        vevent.set('DURATION', 'PT1H');
      }
    }
    await _send(
      'PUT',
      account.home.resolve(_Ref(calendarId, '${event.uid}.ics').path),
      body: file.encode(),
      contentType: 'text/calendar; charset=utf-8',
      headers: {'if-none-match': '*'},
    );
  }

  @override
  Future<void> updateCopy(String id, ReceivedInvitation update) async {
    final ref = _Ref.parse(id);
    final account = await _discover();
    final (data, etag) = await _get(account, ref);
    final ics = IcalComponent.parse(data);
    final old = _master(ics);
    final own = _ownAttendee(account, old, _otherAddresses());
    final attendee = own == null ? accountId : icalAddress(own);
    final rid = update.recurrenceId;
    final replaced =
        (rid == null ? old : _override(ics, rid)) ??
        _newOverride(ics, old, rid!);
    final fresh = IcalComponent.parse(update.event.encode());
    final kept = _ownAttendee(
      account,
      replaced,
      _otherAddresses(),
    )?.params['PARTSTAT'];
    final sameTime =
        _sameTimes(replaced, ics, fresh, update.calendar) &&
        replaced.text('RRULE') == fresh.text('RRULE');
    _keepToSelf(fresh, attendee, sameTime ? _response(kept) : null);
    fresh.components
      ..clear()
      ..addAll(replaced.components);
    ics.components[ics.components.indexOf(replaced)] = fresh;
    for (final zone in update.calendar.components.where(
      (c) => c.name == 'VTIMEZONE',
    )) {
      final tzid = zone.text('TZID');
      if (!ics.components.any(
        (c) => c.name == 'VTIMEZONE' && c.text('TZID') == tzid,
      )) {
        ics.components.insert(0, IcalComponent.parse(zone.encode()));
      }
    }
    await _put(account, ref, ics, etag);
  }

  @override
  Future<void> cancelCopy(String id, ReceivedInvitation cancellation) async {
    final ref = _Ref.parse(id);
    final account = await _discover();
    final (data, etag) = await _get(account, ref);
    final ics = IcalComponent.parse(data);
    final rid = cancellation.recurrenceId;
    final cancelled = rid == null
        ? ics.components.where((c) => c.name == 'VEVENT').toList()
        : [_override(ics, rid) ?? _newOverride(ics, _master(ics), rid)];
    for (final vevent in cancelled) {
      vevent
        ..set('STATUS', 'CANCELLED')
        ..set('SEQUENCE', '${cancellation.sequence}');
    }
    await _put(account, ref, ics, etag);
  }

  @override
  Future<CalendarEvent> copyEvent(String id, {DateTime? occurrence}) {
    final ref = _Ref.parse(id);
    return getEvent(_Ref(ref.calendarPath, ref.resource, occurrence).id);
  }

  /// Marks the organizer and [attendee] so the server schedules nothing, and
  /// sets [response] on [attendee], adding it when it is not invited; a
  /// null [response] asks for an answer again.
  void _keepToSelf(IcalComponent vevent, String attendee, Response? response) {
    if (vevent.property('ORGANIZER') case final organizer?) {
      vevent.properties[vevent.properties.indexOf(organizer)] = IcalProperty(
        'ORGANIZER',
        {...organizer.params, 'SCHEDULE-AGENT': 'NONE'},
        organizer.value,
      );
    }
    final partstat = switch (response) {
      Response.accepted => 'ACCEPTED',
      Response.tentative => 'TENTATIVE',
      Response.declined => 'DECLINED',
      null => 'NEEDS-ACTION',
    };
    final own = vevent
        .all('ATTENDEE')
        .where((a) => icalAddress(a) == attendee.toLowerCase())
        .firstOrNull;
    final mine = IcalProperty(
      'ATTENDEE',
      {...?own?.params, 'PARTSTAT': partstat, 'SCHEDULE-AGENT': 'NONE'}
        ..remove('RSVP'),
      own?.value ?? 'mailto:$attendee',
    );
    if (own == null) {
      vevent.properties.add(mine);
    } else {
      vevent.properties[vevent.properties.indexOf(own)] = mine;
    }
  }

  @override
  Future<void> respond(String id, Response response) =>
      _writeAnswer(id, response, _serverDeliversAnswer);

  @override
  Future<void> cancelEvent(String id) async {
    final ref = _Ref.parse(id);
    if (ref.recurrenceId case final rid?) {
      return cancelOccurrence(_Ref(ref.calendarPath, ref.resource).id, rid);
    }
    final account = await _discover();
    final (data, etag) = await _get(account, ref);
    await _mailCancellation(account, IcalComponent.parse(data));
    await _send(
      'DELETE',
      account.home.resolve(ref.path),
      headers: {'if-match': ?etag},
    );
  }

  /// Sends each attendee of the user's meeting in [ics] its cancellation,
  /// when the outbox sends from the organizer's address. An attendee mailed
  /// on an earlier attempt that failed is not mailed again.
  Future<void> _mailCancellation(_Account account, IcalComponent ics) async {
    final outbox = _outbox;
    final master = _master(ics);
    final organizer = master.property('ORGANIZER');
    if (outbox == null ||
        organizer == null ||
        !account.isUser(organizer) ||
        !await mailsCancellations()) {
      return;
    }
    final from = icalAddress(organizer);
    if (!outbox.sendsFrom(from)) return;
    final mailed =
        _cancellationsMailed['${master.text('UID')} ${_sequence(master)}'] ??=
            {};
    for (final attendee in _invited(master, account, userIsOrganizer: true)) {
      final to = icalAddress(attendee);
      if (mailed.contains(to)) continue;
      await outbox.send(
        imipCancel(
          master,
          ics,
          from: from,
          to: to,
          now: _now(),
          locale: outbox.locale,
        ),
      );
      mailed.add(to);
    }
  }

  @override
  Future<void> cancelOccurrence(
    String seriesId,
    DateTime occurrenceStartUtc,
  ) async {
    final ref = _Ref.parse(seriesId);
    final account = await _discover();
    final (data, etag) = await _get(account, ref);
    final ics = IcalComponent.parse(data);
    final master = _master(ics);
    ics.components.removeWhere((c) {
      final rid = c.property('RECURRENCE-ID');
      return c.name == 'VEVENT' &&
          rid != null &&
          icalInstant(rid, ics) == occurrenceStartUtc;
    });
    master.properties.add(
      _instantLike('EXDATE', master.property('DTSTART')!, occurrenceStartUtc),
    );
    _bumpSequence(master);
    await _put(account, ref, ics, etag);
  }

  void _writeContent(
    IcalComponent vevent,
    EventContent content, {
    bool times = true,
  }) {
    if (times) {
      vevent
        ..set('DTSTART', icalUtc(content.startUtc))
        ..set('DTEND', icalUtc(content.endUtc));
    }
    vevent.setText('SUMMARY', content.title);
    if (content.location case final location?) {
      vevent.setText('LOCATION', location);
    } else {
      vevent.removeAll('LOCATION');
    }
    final description = content.describe(
      serviceLink: vevent.property('URL')?.value,
    );
    if (sameDescription(description, vevent.text('DESCRIPTION'))) return;
    if (description != null) {
      vevent.setText('DESCRIPTION', description);
    } else {
      vevent.removeAll('DESCRIPTION');
    }
  }

  /// Keeps the attendees still wanted, with their answers, adds the new
  /// ones, and makes the user the organizer of a meeting; with no
  /// attendees left the event is a plain one.
  void _writeAttendees(
    IcalComponent vevent,
    _Account account,
    List<String> emails,
  ) {
    final wanted = [for (final e in emails) e.toLowerCase()];
    final existing = vevent.all('ATTENDEE').toList();
    vevent.removeAll('ATTENDEE');
    if (wanted.isEmpty) {
      vevent.removeAll('ORGANIZER');
      return;
    }
    if (vevent.property('ORGANIZER') == null) {
      vevent.set('ORGANIZER', 'mailto:$accountId');
    }
    final self = existing.where(account.isUser).firstOrNull;
    vevent.properties.add(
      self ??
          IcalProperty('ATTENDEE', const {
            'PARTSTAT': 'ACCEPTED',
            'ROLE': 'CHAIR',
          }, 'mailto:$accountId'),
    );
    for (final email in wanted) {
      vevent.properties.add(
        existing
                .where((a) => !account.isUser(a) && icalAddress(a) == email)
                .firstOrNull ??
            IcalProperty('ATTENDEE', const {
              'CUTYPE': 'INDIVIDUAL',
              'PARTSTAT': 'NEEDS-ACTION',
              'ROLE': 'REQ-PARTICIPANT',
              'RSVP': 'TRUE',
            }, 'mailto:$email'),
      );
    }
  }

  /// Marks a change attendees must answer again (RFC 5546 §2.1.4): a new
  /// time, or an occurrence taken out of the series.
  void _bumpSequence(IcalComponent vevent) {
    final sequence =
        int.tryParse(vevent.property('SEQUENCE')?.value ?? '') ?? 0;
    vevent
      ..set('SEQUENCE', '${sequence + 1}')
      ..set('DTSTAMP', icalUtc(_now()));
  }

  List<CalendarEvent> _events(
    _Account account,
    _DavCalendar calendar,
    String resource,
    String data,
    DateTime fromUtc,
    DateTime toUtc,
  ) {
    final ics = IcalComponent.parse(data);
    return [
      if (expandOnServer)
        for (final vevent in ics.components)
          if (vevent.name == 'VEVENT')
            _event(
              account,
              calendar,
              resource,
              vevent,
              ics,
              recurrenceId: switch (vevent.property('RECURRENCE-ID')) {
                final rid? => icalInstant(rid, ics),
                null => null,
              },
            ),
      if (!expandOnServer)
        for (final o in expandEvents(ics, fromUtc, toUtc))
          _event(
            account,
            calendar,
            resource,
            o.event,
            ics,
            recurrenceId: o.recurrenceId,
            startUtc: o.startUtc,
            endUtc: o.endUtc,
          ),
    ].where((e) => !e.cancelled || e.answerByMail).toList();
  }

  CalendarEvent _event(
    _Account account,
    _DavCalendar calendar,
    String resource,
    IcalComponent vevent,
    IcalComponent ics, {
    DateTime? recurrenceId,
    DateTime? startUtc,
    DateTime? endUtc,
  }) {
    final (start, end) = _times(vevent, ics);
    final organizer = vevent.property('ORGANIZER');
    final userIsOrganizer =
        calendar.writable && (organizer == null || account.isUser(organizer));
    final attendees = _invited(
      vevent,
      account,
      userIsOrganizer: userIsOrganizer,
    );
    final own = userIsOrganizer
        ? null
        : _ownAttendee(account, vevent, _otherAddresses());
    final answerByMail =
        own != null && own.params['SCHEDULE-AGENT']?.toUpperCase() == 'NONE';
    final base = _Ref(calendar.path, resource);
    final description = readDescription(
      vevent.text('DESCRIPTION'),
      link: vevent.property('URL')?.value,
    );
    return CalendarEvent(
      providerId: recurrenceId == null
          ? base.id
          : _Ref(calendar.path, resource, recurrenceId).id,
      accountId: accountId,
      calendarId: calendar.path,
      seriesId: recurrenceId == null ? null : base.id,
      uid: vevent.text('UID'),
      sequence: _sequence(vevent),
      recurrenceId: recurrenceId,
      title: vevent.text('SUMMARY') ?? '',
      startUtc: startUtc ?? start,
      endUtc: endUtc ?? end,
      allDay: isIcalDate(vevent.property('DTSTART')!),
      organizerEmail: organizer == null ? null : icalAddress(organizer),
      userIsOrganizer: userIsOrganizer,
      userIsInvited: calendar.writable && !userIsOrganizer && own != null,
      userResponse: switch (own?.params['PARTSTAT']?.toUpperCase()) {
        'ACCEPTED' => Response.accepted,
        'TENTATIVE' => Response.tentative,
        'DECLINED' => Response.declined,
        _ => null,
      },
      canRespond:
          (answerByMail || _serverDeliversAnswer(vevent)) &&
          !_isCancelled(vevent),
      answerByMail: answerByMail,
      cancelled: _isCancelled(vevent),
      answersByMailMayBeMissing: userIsOrganizer && attendees.isNotEmpty,
      attendees: [
        for (final a in attendees)
          Attendee(
            email: icalAddress(a),
            name: switch (a.params['CN']) {
              final String cn when cn.toLowerCase() != icalAddress(a) => cn,
              _ => null,
            },
            status: switch (a.params['PARTSTAT']?.toUpperCase()) {
              'ACCEPTED' => AttendeeStatus.accepted,
              'TENTATIVE' => AttendeeStatus.tentative,
              'DECLINED' => AttendeeStatus.declined,
              _ => AttendeeStatus.needsAction,
            },
          ),
      ],
      location: vevent.text('LOCATION'),
      onlineMeetingUrl: description.link,
      notes: description.notes,
    );
  }

  Future<_Account> _discover() => _account ??=
      () async {
        final server = await _context();
        final root = await _send(
          'PROPFIND',
          server,
          depth: '0',
          body: _propfind('<d:current-user-principal/>'),
        );
        final principalHref = _multistatus(root.body)
            .map((r) => _prop(r, 'current-user-principal', _davNs))
            .nonNulls
            .expand((p) => p.findAllElements('href', namespaceUri: _davNs))
            .first
            .innerText
            .trim();
        final principal = server.resolve(principalHref);
        final props = _multistatus(
          (await _send(
            'PROPFIND',
            principal,
            depth: '0',
            body: _propfind(
              '<c:calendar-home-set/><c:calendar-user-address-set/>'
              '<c:schedule-outbox-URL/>',
            ),
          )).body,
        ).first;
        final home = principal.resolve(
          _prop(props, 'calendar-home-set', _caldavNs)!
              .findAllElements('href', namespaceUri: _davNs)
              .first
              .innerText
              .trim(),
        );
        final hrefs = [
          for (final href
              in _prop(
                    props,
                    'calendar-user-address-set',
                    _caldavNs,
                  )?.findAllElements('href', namespaceUri: _davNs) ??
                  const <XmlElement>[])
            href.innerText.trim(),
        ];
        return _Account(
          home,
          {for (final h in hrefs) _normal(h), accountId.toLowerCase()},
          [
            for (final h in hrefs)
              if (h.toLowerCase().startsWith('mailto:')) _normal(h),
          ],
          schedules:
              _prop(
                props,
                'schedule-outbox-URL',
                _caldavNs,
              )?.findAllElements('href', namespaceUri: _davNs).isNotEmpty ??
              false,
          isCpanel:
              root.headers['server']?.toLowerCase().contains('cpanel') ?? false,
        );
      }().catchError((Object e) {
        _account = null;
        throw e;
      });

  /// Where the server's CalDAV service starts: where `/.well-known/caldav`
  /// redirects, or else the address given (RFC 6764).
  Future<Uri> _context() async {
    final request =
        http.Request('PROPFIND', _server.resolve('/.well-known/caldav'))
          ..followRedirects = false
          ..headers['authorization'] = _authorization
          ..headers['depth'] = '0';
    final response = await _http.send(request);
    await response.stream.drain<void>();
    final location = response.headers['location'];
    if (response.statusCode >= 300 &&
        response.statusCode < 400 &&
        location != null) {
      return _server.resolve(
        Uri.parse(location).replace(userInfo: '').toString(),
      );
    }
    return _server;
  }

  Future<List<_DavCalendar>> _calendars() async {
    final account = await _discover();
    final response = await _send(
      'PROPFIND',
      account.home,
      depth: '1',
      body: _propfind(
        '<d:displayname/><d:resourcetype/><c:supported-calendar-component-set/>'
        '<d:current-user-privilege-set/><a:calendar-color/>',
      ),
    );
    return [
      for (final item in _multistatus(response.body))
        if (_prop(
              item,
              'resourcetype',
              _davNs,
            )?.findElements('calendar', namespaceUri: _caldavNs).isNotEmpty ??
            false)
          if (_holdsEvents(item))
            _DavCalendar(
              Uri.parse(item.href).path,
              _prop(item, 'displayname', _davNs)?.innerText.trim() ??
                  _lastSegment(item.href),
              _prop(item, 'current-user-privilege-set', _davNs)
                      ?.findAllElements('privilege', namespaceUri: _davNs)
                      .expand((p) => p.childElements)
                      .any(
                        (e) => const {
                          'write',
                          'write-content',
                          'all',
                        }.contains(e.localName),
                      ) ??
                  true,
              parseCalendarColor(
                _prop(item, 'calendar-color', _appleNs)?.innerText,
              ),
            ),
    ];
  }

  Future<_DavCalendar> _calendar(String path) async =>
      (await _calendars()).firstWhere(
        (c) => c.path == path,
        orElse: () => _DavCalendar(path, path, true, null),
      );

  Future<(String, String?)> _get(_Account account, _Ref ref) async {
    final response = await _send('GET', account.home.resolve(ref.path));
    return (utf8.decode(response.bodyBytes), response.headers['etag']);
  }

  Future<void> _put(
    _Account account,
    _Ref ref,
    IcalComponent ics,
    String? etag,
  ) => _send(
    'PUT',
    account.home.resolve(ref.path),
    body: ics.encode(),
    contentType: 'text/calendar; charset=utf-8',
    headers: {'if-match': ?etag},
  );

  Future<http.Response> _send(
    String method,
    Uri url, {
    String? body,
    String? depth,
    String contentType = 'application/xml; charset=utf-8',
    Map<String, String> headers = const {},
  }) async {
    final request = http.Request(method, url)
      ..headers['authorization'] = _authorization
      ..headers.addAll(headers);
    if (depth != null) request.headers['depth'] = depth;
    if (body != null) {
      request
        ..headers['content-type'] = contentType
        ..body = body;
    }
    final response = await http.Response.fromStream(await _http.send(request));
    if (response.statusCode >= 300) {
      throw ProviderException(
        response.statusCode,
        response.statusCode == 401
            ? 'The server refused the user name or password'
            : response.reasonPhrase ?? '',
      );
    }
    return response;
  }
}

final class _Account {
  _Account(
    this.home,
    this.addresses,
    this.emails, {
    required this.schedules,
    required this.isCpanel,
  });

  /// The calendar home, on the account's partition host.
  final Uri home;

  /// The user's calendar addresses and principal paths, lower case.
  final Set<String> addresses;

  /// The user's mail addresses, in the server's order.
  final List<String> emails;

  /// Whether the server schedules (RFC 6638), sending invitations itself.
  final bool schedules;

  /// Whether the server names itself cPanel in its Server header.
  final bool isCpanel;

  bool isUser(IcalProperty p) =>
      addresses.contains(_normal(p.value)) ||
      addresses.contains(p.params['EMAIL']?.toLowerCase());
}

final class _DavCalendar {
  const _DavCalendar(this.path, this.name, this.writable, this.color);

  final String path, name;
  final bool writable;
  final int? color;
}

final class _Ref {
  _Ref(this.calendarPath, this.resource, [this.recurrenceId]);

  factory _Ref.parse(String id) {
    final slash = id.indexOf('/');
    final rest = id.substring(slash + 1);
    final at = rest.indexOf('@');
    return _Ref(
      Uri.decodeComponent(id.substring(0, slash)),
      Uri.decodeComponent(at < 0 ? rest : rest.substring(0, at)),
      at < 0
          ? null
          : icalInstant(
              IcalProperty('RECURRENCE-ID', const {}, rest.substring(at + 1)),
              IcalComponent('VCALENDAR'),
            ),
    );
  }

  final String calendarPath, resource;
  final DateTime? recurrenceId;

  String get path => '$calendarPath${Uri.encodeComponent(resource)}';

  String get id =>
      '${Uri.encodeComponent(calendarPath)}/${Uri.encodeComponent(resource)}'
      '${recurrenceId == null ? '' : '@${icalUtc(recurrenceId!)}'}';
}

final class _DavResponse {
  _DavResponse(this.href, this.props);

  final String href;
  final List<XmlElement> props;
}

List<_DavResponse> _multistatus(String body) => [
  for (final response in XmlDocument.parse(
    body,
  ).findAllElements('response', namespaceUri: _davNs))
    _DavResponse(
      response
          .findElements('href', namespaceUri: _davNs)
          .first
          .innerText
          .trim(),
      [
        for (final propstat in response.findElements(
          'propstat',
          namespaceUri: _davNs,
        ))
          if (propstat
                  .findElements('status', namespaceUri: _davNs)
                  .firstOrNull
                  ?.innerText
                  .contains(' 200 ') ??
              true)
            ...propstat
                .findElements('prop', namespaceUri: _davNs)
                .expand((p) => p.childElements),
      ],
    ),
];

XmlElement? _prop(_DavResponse response, String name, String namespace) =>
    response.props
        .where((e) => e.localName == name && e.namespaceUri == namespace)
        .firstOrNull;

bool _holdsEvents(_DavResponse item) {
  final set = _prop(item, 'supported-calendar-component-set', _caldavNs);
  if (set == null) return true;
  return set.childElements.any((c) => c.getAttribute('name') == 'VEVENT');
}

String _propfind(String props) =>
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<d:propfind xmlns:d="DAV:" xmlns:c="$_caldavNs" xmlns:a="$_appleNs">'
    '<d:prop>$props</d:prop>'
    '</d:propfind>';

String _lastSegment(String href) => Uri.decodeComponent(
  Uri.parse(href).pathSegments.lastWhere((s) => s.isNotEmpty),
);

/// A mailto address without its scheme, or a principal path, lower case.
String _normal(String value) {
  final v = value.trim();
  return (v.toLowerCase().startsWith('mailto:') ? v.substring(7) : v)
      .toLowerCase();
}

bool _isCancelled(IcalComponent vevent) =>
    vevent.text('STATUS')?.toUpperCase() == 'CANCELLED';

int _sequence(IcalComponent vevent) =>
    int.tryParse(vevent.text('SEQUENCE') ?? '') ?? 0;

Response? _response(String? partstat) => switch (partstat?.toUpperCase()) {
  'ACCEPTED' => Response.accepted,
  'TENTATIVE' => Response.tentative,
  'DECLINED' => Response.declined,
  _ => null,
};

bool _sameTimes(
  IcalComponent a,
  IcalComponent aCalendar,
  IcalComponent b,
  IcalComponent bCalendar,
) => _times(a, aCalendar) == _times(b, bCalendar);

/// The user's attendee on an invitation: one with an address of the
/// account, else one with another of the user's [others], else the only
/// attendee Apple's apps marked, whose address the user may not have
/// connected. Apple's apps mark every attendee of a copy they made, so
/// with several marked and none of them the user's, there is none. Nor is
/// there one on the organizer's own copy, seen in a shared calendar, where
/// the server notes each attendee's delivery in SCHEDULE-STATUS.
IcalProperty? _ownAttendee(
  _Account account,
  IcalComponent vevent,
  List<String> others,
) {
  final attendees = vevent
      .all('ATTENDEE')
      .where((a) => a.params['SCHEDULE-STATUS'] == null);
  final mine = {for (final o in others) o.toLowerCase()};
  final marked = [
    for (final a in attendees)
      if (a.params['SCHEDULE-AGENT']?.toUpperCase() == 'NONE') a,
  ];
  return attendees.where(account.isUser).firstOrNull ??
      attendees.where((a) => mine.contains(icalAddress(a))).firstOrNull ??
      (marked.length == 1 ? marked.single : null);
}

/// Whether an answer written to this invitation reaches its organizer: when
/// the organizer has an account on the same server, which names them by
/// principal path instead of a mail address.
bool _serverDeliversAnswer(IcalComponent vevent) =>
    vevent.property('ORGANIZER')?.value.startsWith('/') ?? false;

IcalComponent? _override(IcalComponent ics, DateTime rid) =>
    ics.components.where((c) {
      final r = c.property('RECURRENCE-ID');
      return c.name == 'VEVENT' && r != null && icalInstant(r, ics) == rid;
    }).firstOrNull;

/// [instant] written as [start] is: a date, a wall clock in its zone, or UTC.
IcalProperty _instantLike(String name, IcalProperty start, DateTime instant) {
  final zone = start.params['TZID'];
  if (isIcalDate(start)) {
    return IcalProperty(name, const {
      'VALUE': 'DATE',
    }, icalUtc(instant).substring(0, 8));
  }
  if (zone != null && _isIanaZone(zone)) {
    final local = localTime(instant, zone);
    String two(int n) => n.toString().padLeft(2, '0');
    return IcalProperty(
      name,
      {'TZID': zone},
      '${local.year}${two(local.month)}${two(local.day)}'
      'T${two(local.hour)}${two(local.minute)}00',
    );
  }
  return IcalProperty(name, const {}, icalUtc(instant));
}

/// The people [vevent] invites, as the user sees them: each mail address
/// once, without rooms and resources, the organizer, and on the user's own
/// meeting the user.
List<IcalProperty> _invited(
  IcalComponent vevent,
  _Account account, {
  required bool userIsOrganizer,
}) {
  final organizer = vevent.property('ORGANIZER');
  final organizerAddress = organizer == null ? null : icalAddress(organizer);
  final seen = <String>{};
  return [
    for (final a in vevent.all('ATTENDEE'))
      if (!const {
            'ROOM',
            'RESOURCE',
          }.contains(a.params['CUTYPE']?.toUpperCase()) &&
          icalAddress(a).contains('@') &&
          icalAddress(a) != organizerAddress &&
          !(userIsOrganizer && account.isUser(a)) &&
          seen.add(icalAddress(a)))
        a,
  ];
}

IcalComponent _master(IcalComponent ics) => ics.components.firstWhere(
  (c) => c.name == 'VEVENT' && c.property('RECURRENCE-ID') == null,
);

(DateTime, DateTime) _times(IcalComponent vevent, IcalComponent ics) {
  final startProperty = vevent.property('DTSTART')!;
  final start = icalInstant(startProperty, ics);
  if (vevent.property('DTEND') case final end?) {
    return (start, icalInstant(end, ics));
  }
  if (vevent.property('DURATION') case final duration?) {
    return (start, start.add(icalDuration(duration.value)));
  }
  return (
    start,
    isIcalDate(startProperty) ? start.add(const Duration(days: 1)) : start,
  );
}

bool _isIanaZone(String zone) {
  try {
    localTime(DateTime.utc(2026), zone);
    return true;
  } on ArgumentError {
    return false;
  }
}

String _randomUid() {
  final random = Random.secure();
  String hex(int bytes) => [
    for (var i = 0; i < bytes; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join().toUpperCase();
  return '${hex(4)}-${hex(2)}-${hex(2)}-${hex(2)}-${hex(6)}';
}

List<DateTime> _instantsOf(IcalProperty p, IcalComponent ics) => [
  for (final value in p.value.split(','))
    icalInstant(IcalProperty(p.name, p.params, value), ics),
];
