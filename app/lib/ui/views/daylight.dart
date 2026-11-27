// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../../state/settings.dart';

/// Unitempo's amber, from the icon's meridian.
const _sun = Color(0xFFF5B841);

typedef DaylightMarks = ({List<(double, double)> bands, List<double> noons});

/// The daylight at [place] between [start] and [end], as tops and bottoms of
/// bands and the heights of solar noons, in pixels from [start].
DaylightMarks daylightMarks(
  Place place,
  DateTime start,
  DateTime end,
  double hourHeight,
) {
  double y(DateTime at) =>
      at.difference(start).inMicroseconds /
      Duration.microsecondsPerHour *
      hourHeight;
  return (
    bands: [
      for (final band in daylightBetween(
        place.latitude,
        place.longitude,
        start,
        end,
      ))
        (y(band.start), y(band.end)),
    ],
    noons: [
      for (final noon in solarNoonsBetween(
        place.latitude,
        place.longitude,
        start,
        end,
      ))
        y(noon),
    ],
  );
}

/// Shades daylight and draws a thin line at solar noon across a day column.
class DaylightPainter extends CustomPainter {
  DaylightPainter({required this.marks, required this.brightness});

  final DaylightMarks marks;
  final Brightness brightness;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = brightness == Brightness.dark;
    final band = Paint()..color = _sun.withValues(alpha: dark ? 0.07 : 0.12);
    final noon = Paint()
      ..color = _sun.withValues(alpha: dark ? 0.55 : 0.8)
      ..strokeWidth = 1;
    for (final (top, bottom) in marks.bands) {
      canvas.drawRect(Rect.fromLTRB(0, top, size.width, bottom), band);
    }
    for (final y in marks.noons) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), noon);
    }
  }

  @override
  bool shouldRepaint(DaylightPainter old) =>
      old.brightness != brightness ||
      !_same(old.marks.bands, marks.bands) ||
      !_same(old.marks.noons, marks.noons);

  static bool _same<T>(List<T> a, List<T> b) =>
      a.length == b.length &&
      Iterable.generate(a.length).every((i) => a[i] == b[i]);
}
