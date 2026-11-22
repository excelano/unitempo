// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../accounts/accounts.dart';
import '../app.dart';

class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key});

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  Completer<void>? _cancel;

  bool get _connecting => _cancel != null;

  Future<void> _connectGoogle() async {
    final accounts = AppScope.of(context).accounts;
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final cancel = Completer<void>();
    setState(() => _cancel = cancel);
    try {
      await accounts.connectGoogle(cancel: cancel.future);
    } on Object catch (e) {
      if (e is! OAuthException || e.code != 'cancelled') {
        messenger.showSnackBar(SnackBar(content: Text(l.signInFailed('$e'))));
      }
    } finally {
      if (mounted) setState(() => _cancel = null);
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
                }),
                trailing: TextButton(
                  onPressed: () => _disconnect(a),
                  child: Text(l.disconnect),
                ),
              ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: accounts.googleClient == null || _connecting
                    ? null
                    : _connectGoogle,
                icon: _connecting
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add),
                label: Text(l.connectGoogle),
              ),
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
            if (accounts.googleClient == null)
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
