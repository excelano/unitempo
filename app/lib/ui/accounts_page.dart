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
      await accounts.connect(kind, cancel: cancel.future);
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
