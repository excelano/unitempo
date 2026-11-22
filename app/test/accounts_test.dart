// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/accounts/accounts.dart';
import 'package:unitempo/accounts/secret_store.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  final client = GoogleCalendarProvider.oauthClient(
    clientId: 'id',
    clientSecret: 's',
  );
  final tokens = OAuthTokens(
    accessToken: 'a',
    refreshToken: 'r',
    expiresAt: DateTime.utc(2030),
  );

  Future<Accounts> loaded(SecretStore secrets, {OAuthClient? google}) async {
    final accounts = Accounts(
      secrets: secrets,
      googleClient: google,
      openBrowser: (_) async {},
    );
    await accounts.load();
    return accounts;
  }

  MemorySecretStore stored() => MemorySecretStore()
    ..values['accounts'] = jsonEncode([
      {'kind': 'google', 'email': 'me@example.com', 'tokens': tokens.toJson()},
    ]);

  test('stored accounts come back as providers', () async {
    final accounts = await loaded(stored(), google: client);
    expect(accounts.accounts.single.email, 'me@example.com');
    expect(accounts.providers.single.accountId, 'me@example.com');
  });

  test('everything is kept under the one key', () async {
    final secrets = stored();
    await loaded(secrets, google: client);
    expect(secrets.values.keys, ['accounts']);
  });

  test('without a Google client, stored Google accounts are skipped', () async {
    expect((await loaded(stored())).accounts, isEmpty);
  });

  test('disconnecting forgets the account and its tokens', () async {
    final secrets = stored();
    final accounts = await loaded(secrets, google: client);
    await accounts.disconnect(accounts.accounts.single);
    expect(jsonDecode(secrets.values['accounts']!), isEmpty);
    expect((await loaded(secrets, google: client)).accounts, isEmpty);
  });

  test(
    'a store that keeps only the last key written still keeps every account',
    () async {
      final secrets = LastKeyOnlyStore()
        ..values['accounts'] = stored().values['accounts']!;
      final accounts = await loaded(secrets, google: client);
      await accounts.disconnect(accounts.accounts.single);
      await secrets.write('accounts', stored().values['accounts']!);
      expect((await loaded(secrets, google: client)).accounts, hasLength(1));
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
