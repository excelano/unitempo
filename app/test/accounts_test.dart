// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/accounts/accounts.dart';
import 'package:unitempo/accounts/secret_store.dart';
import 'package:unitempo/l10n/app_localizations.dart';
import 'package:unitempo/ui/accounts_page.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  group('sign-in page', donePageTests);
  final clients = {
    AccountKind.google: GoogleCalendarProvider.oauthClient(
      clientId: 'id',
      clientSecret: 's',
    ),
    AccountKind.microsoft: MicrosoftCalendarProvider.oauthClient(
      clientId: 'id',
    ),
  };
  final tokens = OAuthTokens(
    accessToken: 'a',
    refreshToken: 'r',
    expiresAt: DateTime.utc(2030),
  );

  Future<Accounts> loaded(
    SecretStore secrets, {
    Map<AccountKind, OAuthClient> clients = const {},
  }) async {
    final accounts = Accounts(
      secrets: secrets,
      clients: clients,
      openBrowser: (_) async {},
    );
    await accounts.load();
    return accounts;
  }

  MemorySecretStore stored() => MemorySecretStore()
    ..values['accounts'] = jsonEncode([
      {'kind': 'google', 'email': 'me@example.com', 'tokens': tokens.toJson()},
      {
        'kind': 'microsoft',
        'email': 'me@contoso.com',
        'tokens': tokens.toJson(),
      },
    ]);

  test('stored accounts come back as providers of their kind', () async {
    final accounts = await loaded(stored(), clients: clients);
    expect(
      [for (final a in accounts.accounts) a.email],
      ['me@example.com', 'me@contoso.com'],
    );
    expect(accounts.providers, [
      isA<GoogleCalendarProvider>(),
      isA<MicrosoftCalendarProvider>(),
    ]);
  });

  test('everything is kept under the one key', () async {
    final secrets = stored();
    await loaded(secrets, clients: clients);
    expect(secrets.values.keys, ['accounts']);
  });

  test('an account whose kind this build cannot connect is skipped', () async {
    final accounts = await loaded(
      stored(),
      clients: {AccountKind.microsoft: clients[AccountKind.microsoft]!},
    );
    expect(
      [for (final a in accounts.accounts) a.kind],
      [AccountKind.microsoft],
    );
  });

  test('disconnecting forgets the account and its tokens', () async {
    final secrets = stored();
    final accounts = await loaded(secrets, clients: clients);
    await accounts.disconnect(accounts.accounts.first);
    expect(jsonDecode(secrets.values['accounts']!), hasLength(1));
    expect(
      [
        for (final a in (await loaded(secrets, clients: clients)).accounts)
          a.email,
      ],
      ['me@contoso.com'],
    );
  });

  test(
    'a store that keeps only the last key written still keeps every account',
    () async {
      final secrets = LastKeyOnlyStore()
        ..values['accounts'] = stored().values['accounts']!;
      final accounts = await loaded(secrets, clients: clients);
      await accounts.disconnect(accounts.accounts.first);
      expect((await loaded(secrets, clients: clients)).accounts, hasLength(1));
    },
  );
}

/// Behaves as the Linux keyring plugin does: each write replaces
/// everything stored with the one key written.
class LastKeyOnlyStore extends MemorySecretStore {
  @override
  Future<void> write(String key, String value) async => values
    ..clear()
    ..[key] = value;
}

void donePageTests() {
  final l = lookupAppLocalizations(const Locale('de'));

  test('the sign-in page says the user can close it', () {
    final page = signInDonePage(l, returnLink: false);
    expect(page, contains(l.signedInClose));
    expect(page, isNot(contains('com.excelano.unitempo://')));
  });

  test('on a phone it links back to the app', () {
    final page = signInDonePage(l, returnLink: true);
    expect(page, contains('href="com.excelano.unitempo://signed-in"'));
    expect(page, contains(l.returnToApp));
    expect(page, contains('charset="utf-8"'));
  });
}
