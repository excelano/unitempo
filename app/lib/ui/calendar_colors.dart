// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';

/// The colours a calendar can be given, and that a calendar with none of
/// its own takes one of: red, orange, amber, lime, green, teal, blue, navy,
/// purple, pink, brown and grey.
const calendarSwatches = [
  0xFFD84B4B,
  0xFFE8743B,
  0xFFF5B841,
  0xFF8BB547,
  0xFF2E9E5B,
  0xFF1A9393,
  0xFF4A8BD6,
  0xFF1C4C86,
  0xFF7B61C9,
  0xFFC2549E,
  0xFF8D6E63,
  0xFF78858F,
];

/// The colour a calendar shows in: the user's [override], else the
/// service's, else a swatch chosen by the calendar's identity.
int baseColor(Calendar calendar, {int? override}) =>
    override ??
    calendar.color ??
    fallbackColor(calendar.accountId, calendar.id);

/// A swatch for a calendar that has no colour, the same on every run and
/// whatever other calendars are connected (FNV-1a over its identity).
int fallbackColor(String accountId, String calendarId) {
  var hash = 0x811C9DC5;
  for (final unit in '$accountId $calendarId'.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xFFFFFFFF;
  }
  return calendarSwatches[hash % calendarSwatches.length];
}

/// The fill of an event block in [base], softened toward the dark theme's
/// surface, and the black or white text that reads best on it.
(Color, Color) blockColors(int base, Brightness brightness) {
  final color = Color(base);
  final fill = brightness == Brightness.dark
      ? Color.lerp(const Color(0xFF121418), color, 0.7)!
      : color;
  final light = fill.computeLuminance();
  final ink = (light + 0.05) / 0.05 >= 1.05 / (light + 0.05)
      ? Colors.black
      : Colors.white;
  return (fill, ink);
}

/// The fill and text colours of the calendar [calendarId] of [accountId].
(Color, Color) calendarColors(
  BuildContext context,
  String accountId,
  String calendarId,
) {
  final scope = AppScope.of(context);
  final calendar = scope.store.calendars
      .where((c) => c.accountId == accountId && c.id == calendarId)
      .firstOrNull;
  final override = scope.settings.calendarColor(accountId, calendarId);
  final base = calendar == null
      ? override ?? fallbackColor(accountId, calendarId)
      : baseColor(calendar, override: override);
  return blockColors(base, Theme.of(context).brightness);
}
