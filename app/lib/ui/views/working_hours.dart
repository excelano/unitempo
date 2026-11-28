// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// A counterpart's zone and working day, in minutes past midnight on its
/// clock.
typedef WorkingHours = ({String zone, int startMinute, int endMinute});

/// Unitempo's blue, from the icon's dial.
const _work = Color(0xFF4A8BD6);

/// [zone]'s working hours between [start] and [end], as the tops and
/// bottoms of bands in pixels from [start].
List<(double, double)> workingHoursMarks(
  String zone,
  DateTime start,
  DateTime end,
  double hourHeight, {
  required int startMinute,
  required int endMinute,
}) {
  double y(DateTime at) =>
      at.difference(start).inMicroseconds /
      Duration.microsecondsPerHour *
      hourHeight;
  return [
    for (final band in workingHoursBetween(
      zone,
      start,
      end,
      startMinute: startMinute,
      endMinute: endMinute,
    ))
      (y(band.start), y(band.end)),
  ];
}

/// Shades a counterpart's working hours across a day column, with a stripe
/// down its leading edge that stays clear where daylight shades the same
/// hours.
class WorkingHoursPainter extends CustomPainter {
  WorkingHoursPainter({required this.bands, required this.brightness});

  final List<(double, double)> bands;
  final Brightness brightness;

  static const _stripe = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = brightness == Brightness.dark;
    final band = Paint()..color = _work.withValues(alpha: dark ? 0.10 : 0.09);
    final stripe = Paint()..color = _work.withValues(alpha: dark ? 0.6 : 0.7);
    for (final (top, bottom) in bands) {
      canvas
        ..drawRect(Rect.fromLTRB(0, top, size.width, bottom), band)
        ..drawRect(Rect.fromLTRB(0, top, _stripe, bottom), stripe);
    }
  }

  @override
  bool shouldRepaint(WorkingHoursPainter old) =>
      old.brightness != brightness ||
      old.bands.length != bands.length ||
      Iterable.generate(bands.length).any((i) => old.bands[i] != bands[i]);
}
