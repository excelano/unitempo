// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:unitempo/accounts/secret_store.dart';

/// Runs against the real keyring item of this app. The Linux plugin keeps
/// only the key written last, so the test restores `accounts` when done.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the one key Unitempo writes keeps its latest value', (
    tester,
  ) async {
    const store = PlatformSecretStore();
    final saved = await store.read('accounts');
    try {
      await store.write('accounts', 'first');
      await store.write('accounts', 'second');
      expect(await store.read('accounts'), 'second');
    } finally {
      if (saved == null) {
        await store.delete('accounts');
      } else {
        await store.write('accounts', saved);
      }
    }
  });
}
