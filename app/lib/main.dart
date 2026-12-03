// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';
import 'dart:io';

import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';
import 'package:url_launcher/url_launcher.dart';

import 'accounts/accounts.dart';
import 'accounts/google_play.dart';
import 'accounts/secret_store.dart';
import 'accounts/sign_in_sheet.dart';
import 'app.dart';
import 'language.dart';
import 'sample/sample_provider.dart';
import 'state/calendar_store.dart';
import 'state/comeback.dart';
import 'state/inbox_watcher.dart';
import 'state/invitations.dart';
import 'state/kept_list.dart';
import 'state/replies.dart';
import 'ui/open_invitation.dart';
import 'state/locator.dart';
import 'state/settings.dart';

const _googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');
const _googleClientSecret = String.fromEnvironment('GOOGLE_CLIENT_SECRET');

/// The iOS OAuth client in `packaging/google-oauth.toml`; an iOS client has no
/// secret.
const _googleIosClientId =
    '662875515141-uf5p0u0kntep6ruro9be3ref1emtn9ma.apps.googleusercontent.com';

/// The Entra app registration in `packaging/entra-app.toml`.
const _microsoftClientId = '87d275b0-c7ea-49db-81ad-119f0c7937d2';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final zone = await _deviceZone();
  final settings = Settings(kept: FileSettingsStore());
  await settings.load();
  final locator = Locator(settings);
  unawaited(locator.refresh());
  Locale appLanguage() =>
      settings.appLocale ??
      environmentLanguage ??
      WidgetsBinding.instance.platformDispatcher.locale;
  final accounts = Accounts(
    secrets: const PlatformSecretStore(),
    invitationLocale: () =>
        settings.invitationLocale ??
        (appLanguage().languageCode == 'de' ? TimeLocale.de : TimeLocale.en),
    clients: {
      if (Platform.isIOS)
        AccountKind.google: GoogleCalendarProvider.oauthClient(
          clientId: _googleIosClientId,
          ios: true,
        )
      else if (!Platform.isIOS &&
          !Platform.isAndroid &&
          _googleClientId.isNotEmpty)
        AccountKind.google: GoogleCalendarProvider.oauthClient(
          clientId: _googleClientId,
          clientSecret: _googleClientSecret,
        ),
      AccountKind.microsoft: MicrosoftCalendarProvider.oauthClient(
        clientId: _microsoftClientId,
        ios: Platform.isIOS,
      ),
    },
    googlePlay: Platform.isAndroid ? ChannelGooglePlayAuthorization() : null,
    authenticateInSheet: Platform.isIOS ? authenticateInSheet : null,
    openBrowser: (url) async {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    },
  );
  await accounts.load();
  final sample = SampleProvider(
    now: DateTime.now().toUtc(),
    strings: stringsFor(appLanguage()),
    firstWeekday:
        settings.firstDayOfWeek ?? await firstWeekdayFor(appLanguage()),
  );
  final store = CalendarStore(
    accounts.providers.isEmpty ? [sample] : accounts.providers,
    mailedAnswers: FileKeptList('mailed_answers.json'),
  );
  accounts.addListener(
    () => store.useProviders(
      accounts.providers.isEmpty ? [sample] : accounts.providers,
    ),
  );
  final invitations = Invitations(
    store: store,
    kept: FileKeptList('pending_invitations.json'),
  );
  await invitations.load();
  runApp(
    AppScope(
      settings: settings,
      locator: locator,
      accounts: accounts,
      store: store,
      invitations: invitations,
      deviceZone: zone,
      clock: DateTime.now,
      child: const UnitempoApp(),
    ),
  );
  final inboxes = InboxWatcher(
    accounts: accounts,
    invitations: invitations,
    replies: Replies(store),
  );
  void watchAgain() {
    inboxes.stop();
    unawaited(inboxes.start());
  }

  accounts.addListener(watchAgain);
  onComeBack(() {
    unawaited(locator.refresh());
    unawaited(inboxes.refresh());
    unawaited(store.reload());
  });
  Timer.periodic(const Duration(minutes: 15), (_) => store.reload());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    listenForInvitationFiles();
    watchAgain();
  });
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
