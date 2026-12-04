// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/accounts/accounts.dart';
import 'package:unitempo/accounts/google_play.dart';
import 'package:unitempo/accounts/secret_store.dart';
import 'package:unitempo/app.dart';
import 'package:unitempo/sample/sample_provider.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo/state/invitations.dart';
import 'package:unitempo/state/kept_list.dart';
import 'package:unitempo/state/locator.dart';
import 'package:unitempo/state/settings.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// The instant the sample events are laid out around: Wed 11 Mar 2026.
final testNow = DateTime.utc(2026, 3, 11, 12);

Future<AppScope> pumpApp(
  WidgetTester tester, {
  Locale? locale,
  Size size = const Size(1280, 900),
  Accounts? accounts,
  CalendarStore? store,
  KeptList? pending,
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
    kept: pending ?? MemoryKeptList(),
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

/// Play services as the tests need it: a token per account, a chooser that
/// picks [chosen], and a record of every call.
class FakeGooglePlay implements GooglePlayAuthorization {
  FakeGooglePlay({this.isAvailable = true});

  bool isAvailable;
  String chosen = 'me@gmail.com';

  /// The device's name for the [chosen] account, when Play services gives
  /// one; it can differ from the address Google Calendar shows.
  String? accountName;
  bool cancelChooser = false;
  bool grantGoneOnClear = false;
  GoogleGrant? lateGrant;

  /// Holds the chooser open until completed.
  Completer<void>? hold;
  final grants = <String, String>{};
  final calls = <String>[];

  @override
  Future<bool> available() async => isAvailable;

  @override
  Future<GoogleGrant?> authorize({String? email, required bool prompt}) async {
    calls.add('authorize ${email ?? '-'} prompt=$prompt');
    if (email == null) {
      await hold?.future;
      if (cancelChooser) throw const OAuthException('cancelled');
      final token = grants[accountName ?? chosen] ??= 'token-$chosen';
      return (token: token, account: accountName);
    }
    final token = grants[email];
    return token == null ? null : (token: token, account: email);
  }

  @override
  Future<void> clearToken(String token) async {
    calls.add('clear $token');
    if (grantGoneOnClear) {
      grants.removeWhere((_, t) => t == token);
    } else {
      grants.updateAll((_, t) => t == token ? '$token-renewed' : t);
    }
  }

  @override
  Future<void> listenForLateGrants(
    Future<void> Function(GoogleGrant grant) onGrant,
  ) async {
    if (lateGrant case final grant?) {
      lateGrant = null;
      await onGrant(grant);
    }
  }

  @override
  Future<void> revoke(String email) async {
    calls.add('revoke $email');
    grants.remove(email);
  }
}
