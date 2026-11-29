// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:unitempo/accounts/secret_store.dart';
import 'package:unitempo/l10n/app_localizations.dart';
import 'package:unitempo/main.dart' as app;
import 'package:unitempo/ui/event_style.dart';
import 'package:unitempo/ui/home_page.dart';
import 'package:unitempo/ui/views/agenda_view.dart';

/// The App Store screens, on the sample week, in the simulator's language.
/// Each `SHOT <name>` line is packaging/ios/shots.sh's cue to photograph the
/// screen, which then holds still for [hold]. Starts from nothing saved, so
/// it clears this simulator's settings, invitations and accounts.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const hold = Duration(seconds: 4);

  testWidgets('App Store screens', (tester) async {
    final support = await getApplicationSupportDirectory();
    for (final name in ['settings.json', 'pending_invitations.json']) {
      final file = File('${support.path}/$name');
      if (file.existsSync()) file.deleteSync();
    }
    await const PlatformSecretStore().delete('accounts');

    await app.main();
    await tester.pumpAndSettle(const Duration(seconds: 1));
    final l = AppLocalizations.of(tester.element(find.byType(HomePage)));

    Future<void> shoot(String name) async {
      await tester.pumpAndSettle();
      // ignore: avoid_print
      print('SHOT $name');
      await Future<void>.delayed(hold);
    }

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text(l.viewWeek));
    await shoot('1-week');

    await tap(find.textContaining(RegExp(r'^(Wed|Mi)\s\d+$')).first);
    await shoot('2-day');

    await tap(find.text(l.viewAgenda));
    await shoot('3-agenda');

    await tap(
      find
          .ancestor(
            of: find.descendant(
              of: find.byType(AgendaView),
              matching: find.byType(ResponseBadges),
            ),
            matching: find.byType(ListTile),
          )
          .first,
    );
    await shoot('4-event');
    await tap(find.byType(BackButton));

    await tap(find.text(l.viewMonth));
    await shoot('5-month');

    await tap(find.text(l.newEvent));
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -400));
    await shoot('6-editor');
  });
}
