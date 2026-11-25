// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:unitempo/accounts/secret_store.dart';

/// Runs against this app's real keyring item, and restores `accounts`
/// when done.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('an account record, quotes and all, survives a rewrite', (
    tester,
  ) async {
    const store = PlatformSecretStore();
    final saved = await store.read('accounts');
    final record = jsonEncode([
      {
        'kind': 'google',
        'email': 'probe@example.com',
        'tokens': {
          'accessToken': 'ya29.${'a' * 250}',
          'refreshToken': '1//0${'b' * 100}',
          'expiresAt': '2030-01-01T00:00:00.000Z',
        },
      },
    ]);
    try {
      await store.write('accounts', 'first');
      await store.write('accounts', record);
      expect(await store.read('accounts'), record);
    } finally {
      if (saved == null) {
        await store.delete('accounts');
      } else {
        await store.write('accounts', saved);
      }
    }
  });

  testWidgets('a record of several accounts, larger than one Windows '
      'credential holds, survives', (tester) async {
    const store = PlatformSecretStore();
    final saved = await store.read('accounts');
    final record = jsonEncode([
      for (var i = 0; i < 5; i++)
        {
          'kind': 'microsoft',
          'email': 'probe$i@example.com',
          'tokens': {
            'accessToken': 'eyJ${'c' * 2000}',
            'refreshToken': '0.A${'d' * 1000}',
            'expiresAt': '2030-01-01T00:00:00.000Z',
          },
        },
    ]);
    try {
      await store.write('accounts', record);
      expect(await store.read('accounts'), record);
    } finally {
      if (saved == null) {
        await store.delete('accounts');
      } else {
        await store.write('accounts', saved);
      }
    }
  });
}
