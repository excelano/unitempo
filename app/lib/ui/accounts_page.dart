// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../accounts/accounts.dart';
import '../app.dart';
import 'icloud_sign_in.dart';
import '../l10n/app_localizations.dart';

const _returnLink = 'com.excelano.unitempo://signed-in';

/// Completes once the app is in the foreground again.
Future<void> _untilResumed() {
  if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
    return Future.value();
  }
  final resumed = Completer<void>();
  late final AppLifecycleListener listener;
  listener = AppLifecycleListener(
    onResume: () {
      listener.dispose();
      resumed.complete();
    },
  );
  return resumed.future;
}

/// The page the browser shows once sign-in returns to Unitempo. On a phone
/// the browser stays in front, so the page links back to the app.
String signInDonePage(AppLocalizations l, {required bool returnLink}) {
  final escape = const HtmlEscape().convert;
  return '<!doctype html><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width, initial-scale=1">'
      '<title>Unitempo</title>'
      '<body style="font-family: sans-serif; padding: 24px; line-height: 1.5">'
      '<p>${escape(l.signedInClose)}</p>'
      '${returnLink ? '<p><a href="$_returnLink" style="font-size: 1.2em">'
                '${escape(l.returnToApp)}</a></p>'
                '<script>location.href = "$_returnLink";</script>' : ''}';
}

class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key});

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  Completer<void>? _cancel;
  AccountKind? _connecting;

  Future<void> _connect(AccountKind kind) async {
    final accounts = AppScope.of(context).accounts;
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final cancel = Completer<void>();
    setState(() {
      _cancel = cancel;
      _connecting = kind;
    });
    try {
      await accounts.connect(
        kind,
        cancel: cancel.future,
        doneHtml: signInDonePage(l, returnLink: Platform.isAndroid),
        beforeExchange: Platform.isAndroid ? _untilResumed : null,
      );
    } on Object catch (e) {
      if (e is! OAuthException || e.code != 'cancelled') {
        messenger.showSnackBar(SnackBar(content: Text(l.signInFailed('$e'))));
      }
    } finally {
      if (mounted) {
        setState(() {
          _cancel = null;
          _connecting = null;
        });
      }
    }
  }

  Future<void> _disconnect(ConnectedAccount account) async {
    final l = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.disconnectTitle(account.email)),
        content: Text(l.disconnectBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.back),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.disconnect),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await AppScope.of(context).accounts.disconnect(account);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final accounts = AppScope.of(context).accounts;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.accounts)),
      body: ListenableBuilder(
        listenable: accounts,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (accounts.accounts.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(l.noAccounts),
              ),
            for (final a in accounts.accounts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.account_circle_outlined),
                title: Text(a.email),
                subtitle: Text(switch (a.kind) {
                  AccountKind.google => 'Google',
                  AccountKind.microsoft => 'Microsoft',
                  AccountKind.icloud => 'iCloud',
                }),
                trailing: TextButton(
                  onPressed: () => _disconnect(a),
                  child: Text(l.disconnect),
                ),
              ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (kind, label) in [
                  (AccountKind.google, l.connectGoogle),
                  (AccountKind.microsoft, l.connectMicrosoft),
                ])
                  FilledButton.icon(
                    onPressed:
                        !accounts.clients.containsKey(kind) ||
                            _connecting != null
                        ? null
                        : () => _connect(kind),
                    icon: _connecting == kind
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add),
                    label: Text(label),
                  ),
                FilledButton.icon(
                  onPressed: _connecting != null
                      ? null
                      : () => showICloudSignIn(context),
                  icon: const Icon(Icons.add),
                  label: Text(l.connectICloud),
                ),
              ],
            ),
            if (_cancel case final cancel?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l.finishInBrowser,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    TextButton(
                      onPressed: cancel.complete,
                      child: Text(l.cancel),
                    ),
                  ],
                ),
              ),
            if (!accounts.clients.containsKey(AccountKind.google))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  l.googleNotConfigured,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
