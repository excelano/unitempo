// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';
import 'editor/event_editor_page.dart';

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
        listenable: settings,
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
