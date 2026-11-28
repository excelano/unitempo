// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';

/// The search for a time zone, with [ownZone] and the zones used recently
/// offered as chips. A zone searched for or picked from the recent ones
/// becomes the newest recent one.
class ZonePicker extends StatelessWidget {
  const ZonePicker({
    super.key,
    this.picked = const [],
    this.hint,
    this.helper,
    this.ownZone,
    required this.onSelected,
  });

  /// The zones already shown, which are not offered again.
  final List<String> picked;

  /// The field's hint, by default the counterpart's city or zone.
  final String? hint;
  final String? helper;

  /// This device's zone, offered first and not kept as a recent one.
  final String? ownZone;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    void select(String zone) {
      settings.useZone(zone);
      onSelected(zone);
    }

    final own = ownZone;
    final recent = [
      for (final zone in settings.recentZones)
        if (!picked.contains(zone) && zone != own) zone,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Autocomplete<String>(
          optionsBuilder: (value) =>
              zonesMatching(value.text)
                  .where((zone) => !picked.contains(zone))
                  .take(20),
          displayStringForOption: (zone) => '${zoneCity(zone)} · $zone',
          onSelected: select,
          fieldViewBuilder: (context, controller, focus, submit) => TextField(
            controller: controller,
            focusNode: focus,
            onSubmitted: (_) => submit(),
            decoration: InputDecoration(
              isDense: true,
              hintText: hint ?? context.l10n.pickZone,
              helperText: helper,
              helperMaxLines: 2,
              prefixIcon: const Icon(Icons.public, size: 18),
            ),
          ),
        ),
        if (recent.isNotEmpty || own != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (own != null)
                  ActionChip(
                    avatar: const Icon(Icons.my_location, size: 18),
                    label: Text(zoneCity(own)),
                    tooltip: own,
                    onPressed: () => onSelected(own),
                  ),
                for (final zone in recent)
                  ActionChip(
                    avatar: const Icon(Icons.history, size: 18),
                    label: Text(zoneCity(zone)),
                    tooltip: zone,
                    onPressed: () => select(zone),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
