// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/app.dart';
import 'package:unitempo/ui/mail_account_dialog.dart';

import 'harness.dart';

void main() {
  testWidgets('an alias without an @ is not saved and the field says so', (
    tester,
  ) async {
    final scope = await pumpApp(tester);
    unawaited(showMailAccountDialog(navigatorKey.currentContext!));
    await tester.pumpAndSettle();
    final fields = find.byType(EditableText);
    await tester.enterText(fields.at(0), 'me@work.example');
    await tester.enterText(fields.at(1), 'dma@work.example, nobody');
    await tester.enterText(fields.at(2), 'secret');
    await tester.enterText(fields.at(3), 'mail.work.example');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('nobody is not an email address.'), findsOneWidget);
    expect(scope.accounts.mailAccounts, isEmpty);
  });
}
