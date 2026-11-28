// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';
import '../state/settings.dart';
import 'clock.dart';
import 'editor/event_editor_page.dart';
import 'zone_picker.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scope = AppScope.of(context);
    final settings = scope.settings;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l.settings)),
      body: ListenableBuilder(
        listenable: Listenable.merge([settings, scope.locator]),
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            DropdownButtonFormField<String?>(
              initialValue: settings.appLocale?.languageCode,
              decoration: InputDecoration(
                labelText: l.appLanguage,
                border: const OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem(value: null, child: Text(l.languageSystem)),
                DropdownMenuItem(value: 'en', child: Text(l.languageEnglish)),
                DropdownMenuItem(value: 'de', child: Text(l.languageGerman)),
              ],
              onChanged: (code) =>
                  settings.appLocale = code == null ? null : Locale(code),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<TimeLocale?>(
              initialValue: settings.invitationLocale,
              decoration: InputDecoration(
                labelText: l.invitationLanguage,
                helperText: l.invitationLanguageHelp,
                helperMaxLines: 2,
                border: const OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem(value: null, child: Text(l.languageSameAsApp)),
                for (final t in TimeLocale.values)
                  DropdownMenuItem(
                    value: t,
                    child: Text(languageName(context, t)),
                  ),
              ],
              onChanged: (t) => settings.invitationLocale = t,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int?>(
              initialValue: settings.firstDayOfWeek,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l.firstDayOfWeek,
                border: const OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem(value: null, child: Text(l.followLanguage)),
                DropdownMenuItem(
                  value: DateTime.monday,
                  child: Text(context.timeLocale.weekday(DateTime.monday)),
                ),
                DropdownMenuItem(
                  value: DateTime.sunday,
                  child: Text(context.timeLocale.weekday(DateTime.sunday)),
                ),
              ],
              onChanged: (day) => settings.firstDayOfWeek = day,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.showWeekends),
              subtitle: Text(l.showWeekendsHelp),
              value: settings.showWeekends,
              onChanged: (on) => settings.showWeekends = on,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.localDays),
              subtitle: Text(l.localDaysHelp),
              value: settings.localDays,
              onChanged: (on) => settings.localDays = on,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.showLocalTime),
              subtitle: Text(l.showLocalTimeHelp),
              value: settings.showLocalTime,
              onChanged: (on) => settings.showLocalTime = on,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.daylight),
              subtitle: Text(l.daylightHelp),
              value: settings.daylight,
              onChanged: (on) {
                settings.daylight = on;
                scope.locator.useDevice();
              },
            ),
            if (settings.daylight)
              _PlaceSection(
                place: settings.place,
                reading: scope.locator.reading,
                unavailable: scope.locator.unavailable,
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.workingHours),
              subtitle: Text(l.workingHoursHelp),
              value: settings.workingHours,
              onChanged: (on) => settings.workingHours = on,
            ),
            if (settings.workingHours) _WorkingHoursSection(settings: settings),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.recentZones),
              subtitle: Text(
                settings.recentZones.isEmpty
                    ? l.recentZonesNone
                    : settings.recentZones.map(zoneCity).join(', '),
              ),
              trailing: TextButton(
                onPressed: settings.recentZones.isEmpty
                    ? null
                    : settings.clearRecentZones,
                child: Text(l.clearRecentZones),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.courtesyLineSetting),
              subtitle: Text(
                courtesyLine(scope.nowUtc(), locale: context.invitationLocale),
              ),
              value: settings.courtesyLine,
              onChanged: (on) => settings.courtesyLine = on,
            ),
            const Divider(height: 32),
            Text(
              l.deviceZone(
                {
                  zoneAbbreviation(scope.deviceZone, scope.nowUtc()),
                  zoneOffset(scope.deviceZone, scope.nowUtc()),
                }.join(', '),
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whose working hours the day and week views shade, and when their day
/// starts and ends on their clock.
class _WorkingHoursSection extends StatelessWidget {
  const _WorkingHoursSection({required this.settings});

  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    String clock(int minutes) =>
        '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
        '${(minutes % 60).toString().padLeft(2, '0')}';

    Future<void> pick(int minutes, ValueChanged<int> set) async {
      final picked = await showClock(context, minutes ~/ 60, minutes % 60);
      if (picked != null) set(picked.hour * 60 + picked.minute);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (settings.workingZone case final zone?)
            Row(
              children: [
                const Icon(Icons.public, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${zoneCity(zone)} · $zone',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                IconButton(
                  tooltip: l.clearZone(zoneCity(zone)),
                  icon: const Icon(Icons.close),
                  onPressed: () => settings.workingZone = null,
                ),
              ],
            )
          else
            ZonePicker(
              hint: l.zoneSearch,
              helper: l.workingZoneMissing,
              ownZone: AppScope.of(context).deviceZone,
              onSelected: (zone) => settings.workingZone = zone,
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () =>
                    pick(settings.workStart, (m) => settings.workStart = m),
                child: Text(l.workFrom(clock(settings.workStart))),
              ),
              OutlinedButton(
                onPressed: () =>
                    pick(settings.workEnd, (m) => settings.workEnd = m),
                child: Text(l.workTo(clock(settings.workEnd))),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Where the daylight guide shades the day: the place in use and where it
/// came from, and coordinates to enter by hand.
class _PlaceSection extends StatefulWidget {
  const _PlaceSection({
    required this.place,
    required this.reading,
    required this.unavailable,
  });

  final Place? place;
  final bool reading, unavailable;

  @override
  State<_PlaceSection> createState() => _PlaceSectionState();
}

class _PlaceSectionState extends State<_PlaceSection> {
  final _latitude = TextEditingController();
  final _longitude = TextEditingController();

  /// Clears what was typed once the device's place is in use, so the
  /// fields hold only an entry still to be applied.
  @override
  void didUpdateWidget(_PlaceSection old) {
    super.didUpdateWidget(old);
    final place = widget.place;
    if (place != old.place && place != null && !place.pinned) {
      _latitude.clear();
      _longitude.clear();
    }
  }

  @override
  void dispose() {
    _latitude.dispose();
    _longitude.dispose();
    super.dispose();
  }

  /// Degrees within [limit], with a point or a comma before the decimals.
  static double? _degrees(String text, double limit) {
    final value = double.tryParse(text.trim().replaceAll(',', '.'));
    return value != null && value.abs() <= limit ? value : null;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scope = AppScope.of(context);
    final settings = scope.settings;
    final theme = Theme.of(context);
    final place = widget.place;
    final latitude = _degrees(_latitude.text, 90);
    final longitude = _degrees(_longitude.text, 180);

    Widget field(TextEditingController controller, String label) => Expanded(
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(
          signed: true,
          decimal: true,
        ),
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (place != null)
            Text(switch ('${place.latitude.toStringAsFixed(2)}, '
                '${place.longitude.toStringAsFixed(2)}') {
              final coordinates when place.pinned => l.placeEntered(
                coordinates,
              ),
              final coordinates => l.placeFromDevice(coordinates),
            }, style: theme.textTheme.bodyMedium)
          else if (widget.reading)
            Text(l.placeAsking, style: theme.textTheme.bodyMedium)
          else if (widget.unavailable)
            Text(l.placeUnavailable, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 12),
          Row(
            children: [
              field(_latitude, l.latitude),
              const SizedBox(width: 12),
              field(_longitude, l.longitude),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            l.coordinatesHelp,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: latitude == null || longitude == null
                    ? null
                    : () => settings.place = Place(
                        latitude,
                        longitude,
                        pinned: true,
                      ),
                child: Text(l.useCoordinates),
              ),
              if (place?.pinned ?? false)
                OutlinedButton(
                  onPressed: scope.locator.useDevice,
                  child: Text(l.useDeviceLocation),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
