// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';
import 'package:url_launcher/url_launcher.dart';

import 'accounts/accounts.dart';
import 'accounts/secret_store.dart';
import 'app.dart';
import 'sample/sample_provider.dart';
import 'state/calendar_store.dart';
import 'state/settings.dart';

const _googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');
const _googleClientSecret = String.fromEnvironment('GOOGLE_CLIENT_SECRET');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final zone = await _deviceZone();
  final accounts = Accounts(
    secrets: const PlatformSecretStore(),
    googleClient: _googleClientId.isEmpty
        ? null
        : GoogleCalendarProvider.oauthClient(
            clientId: _googleClientId,
            clientSecret: _googleClientSecret,
          ),
    openBrowser: (url) async {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    },
  );
  await accounts.load();
  final sample = SampleProvider(now: DateTime.now().toUtc());
  final store = CalendarStore(
    accounts.providers.isEmpty ? [sample] : accounts.providers,
  );
  accounts.addListener(
    () => store.useProviders(
      accounts.providers.isEmpty ? [sample] : accounts.providers,
    ),
  );
  runApp(
    AppScope(
      settings: Settings(),
      accounts: accounts,
      store: store,
      deviceZone: zone,
      clock: DateTime.now,
      child: const UnitempoApp(),
    ),
  );
}

/// The device's IANA zone, or UTC when the platform names none the zone
/// database knows.
Future<String> _deviceZone() async {
  try {
    final zone = (await FlutterTimezone.getLocalTimezone()).identifier;
    localTime(DateTime.now(), zone);
    return zone;
  } on Object {
    return 'UTC';
  }
}
