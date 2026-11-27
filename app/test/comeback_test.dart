// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/state/comeback.dart';

void main() {
  testWidgets('the app coming back to the front is heard, its first '
      'appearance is not', (tester) async {
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    var heard = 0;
    final listener = onComeBack(() => heard++);
    addTearDown(listener.dispose);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(heard, 0);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(heard, 1);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(heard, 2);
  });
}
