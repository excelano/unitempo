// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:unitempo/accounts/secret_store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('two writes in a row both persist', (tester) async {
    const store = PlatformSecretStore();
    await store.write('probe:a', 'first');
    await store.write('probe:b', 'second');
    final a = await store.read('probe:a');
    final b = await store.read('probe:b');
    await store.delete('probe:a');
    await store.delete('probe:b');
    expect((a, b), ('first', 'second'));
  });
}
