// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/accounts/accounts.dart';
import 'package:unitempo/accounts/secret_store.dart';
import 'package:unitempo/app.dart';
import 'package:unitempo/sample/sample_provider.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo/state/invitations.dart';
import 'package:unitempo/state/locator.dart';
import 'package:unitempo/state/settings.dart';

/// The instant the sample events are laid out around: Wed 11 Mar 2026.
final testNow = DateTime.utc(2026, 3, 11, 12);

Future<AppScope> pumpApp(
  WidgetTester tester, {
  Locale? locale,
  Size size = const Size(1280, 900),
  Accounts? accounts,
  CalendarStore? store,
  PendingStore? pending,
  bool localDays = false,
  DateTime? now,
  Settings? settings,
  ReadLocation? read,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final calendarStore = store ?? CalendarStore([SampleProvider(now: testNow)]);
  final invitations = Invitations(
    store: calendarStore,
    kept: pending ?? MemoryPendingStore(),
  );
  await invitations.load();
  final kept = (settings ?? Settings())
    ..appLocale = locale
    ..localDays = localDays;
  final scope = AppScope(
    settings: kept,
    locator: Locator(kept, read: read ?? ({required ask}) async => null),
    accounts:
        accounts ??
        Accounts(
          secrets: MemorySecretStore(),
          clients: const {},
          openBrowser: (_) async {},
        ),
    store: calendarStore,
    invitations: invitations,
    deviceZone: 'America/Chicago',
    clock: () => now ?? testNow,
    child: const UnitempoApp(),
  );
  await tester.pumpWidget(scope);
  await tester.pumpAndSettle();
  return scope;
}
