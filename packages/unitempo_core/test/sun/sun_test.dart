// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// The sunrise, sunset and solar noon of Bogenzeit's golden vectors
/// (excelano/bogenzeit, `vectors/bz_vectors.json`), one entry per solar date.
final _vectors =
    (jsonDecode(File('test/sun/sun_vectors.json').readAsStringSync()) as List)
        .cast<Map<String, Object?>>();

Map<String, Object?> _vector(String name) =>
    _vectors.singleWhere((v) => v['name'] == name);

DateTime? _instant(Object? text) =>
    text == null ? null : DateTime.parse(text as String);

Matcher _near(
  DateTime expected, [
  Duration within = const Duration(seconds: 1),
]) => predicate<DateTime>(
  (actual) => actual.isUtc && actual.difference(expected).abs() <= within,
  'within $within of $expected',
);

void main() {
  test('sunDay matches the Bogenzeit vectors', () {
    for (final v in _vectors) {
      final day = sunDay(
        DateTime.parse('${v['date']}T00:00:00Z'),
        (v['lat'] as num).toDouble(),
        (v['lon'] as num).toDouble(),
      );
      final sunrise = _instant(v['sunrise']);
      final sunset = _instant(v['sunset']);
      expect(day.noon, _near(_instant(v['noon'])!), reason: '${v['name']}');
      if (sunrise == null) {
        expect(day.sunrise, isNull, reason: '${v['name']}');
        expect(day.sunset, isNull, reason: '${v['name']}');
      } else {
        expect(day.sunrise, _near(sunrise), reason: '${v['name']}');
        expect(day.sunset, _near(sunset!), reason: '${v['name']}');
      }
      expect(day.polarDay, v['polar'] == 'day', reason: '${v['name']}');
    }
  });

  test('daylightBetween a UTC day in Houston in November holds one band', () {
    final bands = daylightBetween(
      29.76,
      -95.37,
      DateTime.utc(2026, 11, 1),
      DateTime.utc(2026, 11, 2),
    );
    final v = _vector('Houston, 2026-11-01');
    expect(bands, hasLength(1));
    expect(bands.single.start, _near(_instant(v['sunrise'])!));
    expect(bands.single.end, _near(_instant(v['sunset'])!));
  });

  test('daylightBetween a UTC day in Philmont in June holds two bands', () {
    final from = DateTime.utc(2027, 6, 22);
    final to = DateTime.utc(2027, 6, 23);
    final bands = daylightBetween(36.45, -104.95, from, to);
    expect(bands, hasLength(2));
    expect(bands.first.start, from);
    expect(
      bands.first.end,
      _near(_instant(_vector('Philmont, 2027-06-21')['sunset'])!),
    );
    expect(
      bands.last.start,
      _near(DateTime.utc(2027, 6, 22, 11, 41, 39), const Duration(seconds: 60)),
    );
    expect(bands.last.end, to);
  });

  test('daylightBetween across the date line', () {
    for (final name in ['Suva, 2027-01-01', 'Apia, 2026-12-31']) {
      final v = _vector(name);
      final noon = _instant(v['noon'])!;
      final bands = daylightBetween(
        (v['lat'] as num).toDouble(),
        (v['lon'] as num).toDouble(),
        noon.subtract(const Duration(hours: 12)),
        noon.add(const Duration(hours: 12)),
      );
      expect(
        bands.where(
          (b) =>
              b.start.difference(_instant(v['sunrise'])!).abs() <=
                  const Duration(seconds: 1) &&
              b.end.difference(_instant(v['sunset'])!).abs() <=
                  const Duration(seconds: 1),
        ),
        hasLength(1),
        reason: name,
      );
      for (var i = 1; i < bands.length; i++) {
        expect(
          bands[i].start.isBefore(bands[i - 1].end),
          isFalse,
          reason: name,
        );
      }
    }
  });

  test('polar night has no daylight and polar day all of it', () {
    final night = _instant(_vector('Tromsø, 2026-12-21')['noon'])!;
    final nightFrom = night.subtract(const Duration(hours: 12));
    final nightTo = night.add(const Duration(hours: 12));
    expect(daylightBetween(69.65, 18.96, nightFrom, nightTo), isEmpty);
    expect(solarNoonsBetween(69.65, 18.96, nightFrom, nightTo), [_near(night)]);

    final day = _instant(_vector('Tromsø, 2027-06-21')['noon'])!;
    final dayFrom = day.subtract(const Duration(hours: 12));
    final dayTo = day.add(const Duration(hours: 12));
    final bands = daylightBetween(69.65, 18.96, dayFrom, dayTo);
    expect(bands, hasLength(1));
    expect(bands.single.start, dayFrom);
    expect(bands.single.end, dayTo);
  });

  test('the night beside a polar day straddles its solar midnight', () {
    for (final (last, first) in [
      (DateTime.utc(2027, 5, 18), DateTime.utc(2027, 5, 19)),
      (DateTime.utc(2027, 7, 26), DateTime.utc(2027, 7, 27)),
    ]) {
      final midnight = DateTime.fromMicrosecondsSinceEpoch(
        (sunDay(last, 69.65, 18.96).noon.microsecondsSinceEpoch +
                sunDay(first, 69.65, 18.96).noon.microsecondsSinceEpoch) ~/
            2,
        isUtc: true,
      );
      final bands = daylightBetween(
        69.65,
        18.96,
        midnight.subtract(const Duration(hours: 12)),
        midnight.add(const Duration(hours: 12)),
      );
      expect(bands, hasLength(2), reason: '$last');
      final dusk = midnight.difference(bands.first.end);
      final dawn = bands.last.start.difference(midnight);
      expect(dusk, greaterThan(Duration.zero), reason: '$last');
      expect(dawn, greaterThan(Duration.zero), reason: '$last');
      expect(
        (dusk - dawn).abs(),
        lessThan(const Duration(minutes: 1)),
        reason: '$last',
      );
    }
  });
}
