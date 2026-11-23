// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

  group('iCloud', () {
    const multistatus = '<?xml version="1.0"?><multistatus xmlns="DAV:">';
    final icloudServer = MockClient((r) async {
      if (r.headers['authorization'] !=
          'Basic ${base64.encode(utf8.encode('me@icloud.example:abcd-efgh-ijkl-mnop'))}') {
        return http.Response('', 401);
      }
      return switch (r.url.path) {
        '/' => http.Response(
          '$multistatus<response><href>/</href><propstat><prop>'
          '<current-user-principal><href>/1/principal/</href>'
          '</current-user-principal></prop></propstat></response></multistatus>',
          207,
        ),
        '/1/principal/' => http.Response(
          '$multistatus<response><href>/1/principal/</href><propstat><prop>'
          '<calendar-home-set xmlns="urn:ietf:params:xml:ns:caldav">'
          '<href xmlns="DAV:">/1/calendars/</href></calendar-home-set>'
          '<calendar-user-address-set xmlns="urn:ietf:params:xml:ns:caldav">'
          '<href xmlns="DAV:">mailto:me@example.com</href>'
          '<href xmlns="DAV:">mailto:someone@icloud.com</href>'
          '</calendar-user-address-set>'
          '</prop></propstat></response></multistatus>',
          207,
        ),
        _ => http.Response('$multistatus</multistatus>', 207),
      };
    });

    Accounts icloudAccounts(SecretStore secrets) => Accounts(
      secrets: secrets,
      clients: const {},
      openBrowser: (_) async {},
      httpClient: icloudServer,
    );

    test('a stored iCloud account loads without an OAuth client', () async {
      final secrets = MemorySecretStore()
        ..values['accounts'] = jsonEncode([
          {'kind': 'icloud', 'email': 'me@icloud.example', 'password': 'pw'},
        ]);
      final accounts = Accounts(
        secrets: secrets,
        clients: const {},
        openBrowser: (_) async {},
      );
      await accounts.load();
      expect(accounts.providers.single, isA<ICloudCalendarProvider>());
      expect(accounts.accounts.single.kind, AccountKind.icloud);
    });

    test('connecting checks the password with iCloud, then keeps it', () async {
      final secrets = MemorySecretStore();
      final accounts = icloudAccounts(secrets);
      await accounts.connectICloud(
        ' Me@iCloud.example ',
        'abcd efgh ijkl mnop',
      );
      expect(accounts.accounts.single.email, 'me@icloud.example');
      expect(jsonDecode(secrets.values['accounts']!), [
        {
          'kind': 'icloud',
          'email': 'me@icloud.example',
          'password': 'abcd-efgh-ijkl-mnop',
        },
      ]);
    });

    test('its iCloud Mail address sends answers, with its password', () async {
      final accounts = icloudAccounts(MemorySecretStore());
      await accounts.connectICloud('me@icloud.example', 'abcd-efgh-ijkl-mnop');
      final sender = (await accounts.mailSenders()).single;
      expect(sender.account.address, 'someone@icloud.com');
      expect(sender.account.username, 'someone@icloud.com');
      expect(sender.account.server, iCloudMailServer);
      expect(sender.password, 'abcd-efgh-ijkl-mnop');
    });

    test('a refused password is not kept', () async {
      final secrets = MemorySecretStore();
      final accounts = icloudAccounts(secrets);
      await expectLater(
        accounts.connectICloud('me@icloud.example', 'wrong'),
        throwsA(
          isA<ProviderException>().having((e) => e.statusCode, 'status', 401),
        ),
      );
      expect(accounts.accounts, isEmpty);
      expect(secrets.values, isEmpty);
    });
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
