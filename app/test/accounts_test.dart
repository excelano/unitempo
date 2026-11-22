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

  Future<Accounts> loaded(
    MemorySecretStore secrets, {
    OAuthClient? google,
  }) async {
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
      {'kind': 'google', 'email': 'me@example.com'},
    ])
    ..values['tokens:google:me@example.com'] = jsonEncode(tokens.toJson());

  test('stored accounts come back as providers', () async {
    final accounts = await loaded(stored(), google: client);
    expect(accounts.accounts.single.email, 'me@example.com');
    expect(accounts.providers.single.accountId, 'me@example.com');
  });

  test('without a Google client, stored Google accounts are skipped', () async {
    expect((await loaded(stored())).accounts, isEmpty);
  });

  test('disconnecting forgets the tokens and the account', () async {
    final secrets = stored();
    final accounts = await loaded(secrets, google: client);
    await accounts.disconnect(accounts.accounts.single);
    expect(secrets.values.containsKey('tokens:google:me@example.com'), isFalse);
    expect((await loaded(secrets, google: client)).accounts, isEmpty);
  });
}
