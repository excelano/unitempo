// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import '../time/zone.dart';

/// One content line: `NAME;PARAM=value:value`, parameters unquoted.
final class IcalProperty {
  IcalProperty(this.name, Map<String, String> params, this.value)
    : params = Map.of(params);

  final String name;
  final Map<String, String> params;
  final String value;

  String get text => _unescape(value);

  String encode() {
    final buffer = StringBuffer(name);
    params.forEach((key, value) {
      buffer.write(';$key=');
      buffer.write(RegExp('[;:,]').hasMatch(value) ? '"$value"' : value);
    });
    buffer.write(':$value');
    return buffer.toString();
  }
}

/// A component such as VCALENDAR, VEVENT or VALARM, keeping every property
/// in order so that what Unitempo does not change is written back as read.
final class IcalComponent {
  IcalComponent(this.name);

  final String name;
  final properties = <IcalProperty>[];
  final components = <IcalComponent>[];

  factory IcalComponent.parse(String source) {
    final lines = source
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp('\n[ \t]'), '')
        .split('\n')
        .where((l) => l.isNotEmpty);
    final stack = <IcalComponent>[];
    IcalComponent? root;
    for (final line in lines) {
      final property = _parseLine(line);
      if (property.name == 'BEGIN') {
        final component = IcalComponent(property.value.toUpperCase());
        if (stack.isEmpty) {
          root = component;
        } else {
          stack.last.components.add(component);
        }
        stack.add(component);
      } else if (property.name == 'END') {
        if (stack.isNotEmpty) stack.removeLast();
      } else if (stack.isNotEmpty) {
        stack.last.properties.add(property);
      }
    }
    return root ?? (throw const FormatException('no iCalendar component'));
  }

  IcalProperty? property(String name) =>
      properties.where((p) => p.name == name).firstOrNull;

  Iterable<IcalProperty> all(String name) =>
      properties.where((p) => p.name == name);

  /// The text of the first [name] property; null when there is none or it
  /// is blank.
  String? text(String name) => switch (property(name)?.text) {
    final text? when text.trim().isNotEmpty => text,
    _ => null,
  };

  /// Replaces the first [name] property where it stands, removing any others,
  /// or adds it at the end.
  void set(String name, String value, {Map<String, String> params = const {}}) {
    final replacement = IcalProperty(name, params, value);
    final at = properties.indexWhere((p) => p.name == name);
    if (at < 0) {
      properties.add(replacement);
      return;
    }
    properties[at] = replacement;
    for (var i = properties.length - 1; i > at; i--) {
      if (properties[i].name == name) properties.removeAt(i);
    }
  }

  void setText(String name, String text) => set(name, _escape(text));

  void removeAll(String name) => properties.removeWhere((p) => p.name == name);

  String encode() {
    final buffer = StringBuffer();
    void write(IcalComponent c) {
      buffer.write(_fold('BEGIN:${c.name}'));
      for (final p in c.properties) {
        buffer.write(_fold(p.encode()));
      }
      c.components.forEach(write);
      buffer.write(_fold('END:${c.name}'));
    }

    write(this);
    return buffer.toString();
  }
}

/// `20261203T160000Z`
String icalUtc(DateTime instant) {
  final t = instant.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year.toString().padLeft(4, '0')}${two(t.month)}${two(t.day)}'
      'T${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
}

/// The address of an ORGANIZER or ATTENDEE, lower case: its EMAIL
/// parameter, or its value without `mailto:`.
String icalAddress(IcalProperty property) {
  final value = property.value.trim();
  return (property.params['EMAIL'] ??
          (value.toLowerCase().startsWith('mailto:')
              ? value.substring(7)
              : value))
      .toLowerCase();
}

/// `PT1H30M`, `P1D`, `P2W`
Duration icalDuration(String value) {
  final m = RegExp(
    r'^([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$',
  ).firstMatch(value);
  if (m == null) return Duration.zero;
  int n(int g) => int.tryParse(m.group(g) ?? '') ?? 0;
  final d = Duration(
    days: n(2) * 7 + n(3),
    hours: n(4),
    minutes: n(5),
    seconds: n(6),
  );
  return m.group(1) == '-' ? -d : d;
}

bool isIcalDate(IcalProperty property) =>
    property.params['VALUE'] == 'DATE' || property.value.length == 8;

/// A DTSTART, DTEND, RECURRENCE-ID or EXDATE value as a UTC instant. A date
/// is that date as a UTC day; a time in a named zone is converted, through
/// [calendar]'s VTIMEZONE when the name is not an IANA zone; a floating
/// time is read as UTC. Throws a [FormatException] for a malformed value.
DateTime icalInstant(IcalProperty property, IcalComponent calendar) {
  final v = property.value.split(',').first;
  final wall = _wallClock(v);
  if (isIcalDate(property) || v.endsWith('Z')) return wall;
  final zone = property.params['TZID'];
  if (zone == null) return wall;
  try {
    return utcFromWallClock(wall, zone);
  } on ArgumentError {
    return wall.subtract(_vtimezoneOffset(calendar, zone, wall));
  }
}

final _dateTimeValue = RegExp(
  r'^(\d{4})(\d\d)(\d\d)(?:T(\d\d)(\d\d)(\d\d)Z?)?$',
);

/// `20261203` or `20261203T160000`, with or without `Z`, as its date and
/// time read in UTC.
DateTime _wallClock(String value) {
  final m = _dateTimeValue.firstMatch(value);
  if (m == null) throw FormatException('not a date or time', value);
  int at(int group) => int.parse(m.group(group) ?? '0');
  return DateTime.utc(at(1), at(2), at(3), at(4), at(5), at(6));
}

DateTime? _tryWallClock(String? value) {
  if (value == null) return null;
  try {
    return _wallClock(value);
  } on FormatException {
    return null;
  }
}

/// The offset from UTC that [calendar]'s VTIMEZONE named [zone] gives at
/// the wall clock time [wall]: that of its STANDARD or DAYLIGHT observance
/// that began last, each begun on its DTSTART and again on each yearly
/// RRULE date (BYMONTH and BYDAY, as `2SU` or `-1SU`). Zero when there is
/// no such VTIMEZONE.
Duration _vtimezoneOffset(IcalComponent calendar, String zone, DateTime wall) {
  final timezone = calendar.components
      .where((c) => c.name == 'VTIMEZONE' && c.text('TZID') == zone)
      .firstOrNull;
  if (timezone == null) return Duration.zero;
  final observances = [
    for (final o in timezone.components)
      if (o.name == 'STANDARD' || o.name == 'DAYLIGHT') o,
  ];
  DateTime? latest;
  Duration? offset;
  for (final o in observances) {
    final to = _utcOffset(o.text('TZOFFSETTO'));
    final first = _tryWallClock(o.text('DTSTART'));
    if (to == null || first == null) continue;
    for (final onset in _onsets(o, first, wall.year)) {
      if (onset.isAfter(wall) || onset.isBefore(first)) continue;
      if (latest == null || onset.isAfter(latest)) {
        latest = onset;
        offset = to;
      }
    }
  }
  return offset ??
      _utcOffset(
        (observances.where((o) => o.name == 'STANDARD').firstOrNull ??
                observances.firstOrNull)
            ?.text('TZOFFSETTO'),
      ) ??
      Duration.zero;
}

/// When observance [o], first begun at [first], begins in [year] and the
/// year before.
List<DateTime> _onsets(IcalComponent o, DateTime first, int year) {
  final rule = o.text('RRULE');
  if (rule == null) return [first];
  final parts = {
    for (final part in rule.split(';'))
      if (part.split('=') case [final key, final value])
        key.toUpperCase(): value,
  };
  final month = int.tryParse(parts['BYMONTH'] ?? '');
  final byDay = RegExp(
    r'^([+-]?\d+)?(SU|MO|TU|WE|TH|FR|SA)$',
  ).firstMatch(parts['BYDAY']?.toUpperCase() ?? '');
  if (parts['FREQ']?.toUpperCase() != 'YEARLY' || month == null) {
    return [first];
  }
  final until = _tryWallClock(parts['UNTIL']);
  return [
    for (final y in [year - 1, year])
      if (_yearlyOnset(y, month, byDay, first) case final onset?)
        if (until == null || !onset.isAfter(until)) onset,
  ];
}

DateTime? _yearlyOnset(
  int year,
  int month,
  RegExpMatch? byDay,
  DateTime first,
) {
  DateTime at(int day) =>
      DateTime.utc(year, month, day, first.hour, first.minute, first.second);
  if (byDay == null) return at(first.day);
  const days = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
  final weekday = days.indexOf(byDay.group(2)!) + 1;
  final n = int.tryParse(byDay.group(1) ?? '') ?? 1;
  final daysInMonth = DateTime.utc(year, month + 1, 0).day;
  if (n > 0) {
    final firstDay = DateTime.utc(year, month).weekday;
    final day = 1 + (weekday - firstDay) % 7 + (n - 1) * 7;
    return day > daysInMonth ? null : at(day);
  }
  final lastDay = DateTime.utc(year, month, daysInMonth).weekday;
  final day = daysInMonth - (lastDay - weekday) % 7 + (n + 1) * 7;
  return day < 1 ? null : at(day);
}

/// `-0500` or `+0530` as a duration.
Duration? _utcOffset(String? offset) {
  final m = RegExp(r'^([+-])(\d\d)(\d\d)').firstMatch(offset ?? '');
  if (m == null) return null;
  final d = Duration(hours: int.parse(m[2]!), minutes: int.parse(m[3]!));
  return m[1] == '-' ? -d : d;
}

IcalProperty _parseLine(String line) {
  final params = <String, String>{};
  var i = 0;
  while (i < line.length && line[i] != ';' && line[i] != ':') {
    i++;
  }
  final name = line.substring(0, i).toUpperCase();
  while (i < line.length && line[i] == ';') {
    final eq = line.indexOf('=', i);
    if (eq < 0) break;
    final key = line.substring(i + 1, eq).toUpperCase();
    var j = eq + 1;
    final value = StringBuffer();
    var quoted = false;
    while (j < line.length) {
      final c = line[j];
      if (c == '"') {
        quoted = !quoted;
      } else if (!quoted && (c == ';' || c == ':')) {
        break;
      } else {
        value.write(c);
      }
      j++;
    }
    params[key] = value.toString();
    i = j;
  }
  return IcalProperty(
    name,
    params,
    i < line.length ? line.substring(i + 1) : '',
  );
}

String _escape(String text) => text
    .replaceAll(r'\', r'\\')
    .replaceAll(';', r'\;')
    .replaceAll(',', r'\,')
    .replaceAll('\n', r'\n');

String _unescape(String value) => value.replaceAllMapped(
  RegExp(r'\\([\\;,nN])'),
  (m) => switch (m[1]) {
    'n' || 'N' => '\n',
    final other => other!,
  },
);

/// The line with CRLF, folded so no physical line exceeds 75 octets.
String _fold(String line) {
  final out = StringBuffer();
  var octets = 0;
  var limit = 75;
  for (final rune in line.runes) {
    final char = String.fromCharCode(rune);
    final size = utf8.encode(char).length;
    if (octets + size > limit) {
      out.write('\r\n ');
      octets = 1;
      limit = 75;
    }
    out.write(char);
    octets += size;
  }
  out.write('\r\n');
  return out.toString();
}
