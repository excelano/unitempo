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
/// time is read as UTC.
DateTime icalInstant(IcalProperty property, IcalComponent calendar) {
  final v = property.value.split(',').first;
  int at(int from, int length) => int.parse(v.substring(from, from + length));
  final wall = DateTime.utc(
    at(0, 4),
    at(4, 2),
    at(6, 2),
    v.length > 8 ? at(9, 2) : 0,
    v.length > 8 ? at(11, 2) : 0,
    v.length > 8 ? at(13, 2) : 0,
  );
  if (isIcalDate(property) || v.endsWith('Z')) return wall;
  final zone = property.params['TZID'];
  if (zone == null) return wall;
  try {
    return utcFromWallClock(wall, zone);
  } on ArgumentError {
    return wall.subtract(_standardOffset(calendar, zone) ?? Duration.zero);
  }
}

/// The standard-time offset a VTIMEZONE gives for [zone]. Daylight saving
/// is not applied; it serves only zones the IANA database does not name.
Duration? _standardOffset(IcalComponent calendar, String zone) {
  final timezone = calendar.components
      .where((c) => c.name == 'VTIMEZONE' && c.text('TZID') == zone)
      .firstOrNull;
  final standard =
      timezone?.components.where((c) => c.name == 'STANDARD').firstOrNull ??
      timezone?.components.firstOrNull;
  final offset = standard?.text('TZOFFSETTO');
  if (offset == null || offset.length < 5) return null;
  final sign = offset.startsWith('-') ? -1 : 1;
  return Duration(
        hours: int.parse(offset.substring(1, 3)),
        minutes: int.parse(offset.substring(3, 5)),
      ) *
      sign;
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
