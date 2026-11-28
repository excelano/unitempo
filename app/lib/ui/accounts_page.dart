// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../accounts/accounts.dart';
import '../app.dart';
import 'caldav_sign_in.dart';
import 'icloud_sign_in.dart';
import 'mail_account_dialog.dart';
import 'subscribe_dialog.dart';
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
    final inBrowser = !(kind == AccountKind.google && accounts.usesGooglePlay);
    setState(() {
      _cancel = inBrowser ? cancel : null;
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
    final subscribed = account.kind == AccountKind.subscription;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          subscribed
              ? l.unsubscribeTitle(account.name ?? account.email)
              : l.disconnectTitle(account.email),
        ),
        content: Text(
          subscribed
              ? l.unsubscribeBody
              : AppScope.of(context).accounts.revokesOnDisconnect(account)
              ? l.disconnectRevokeBody
              : l.disconnectBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.back),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(subscribed ? l.unsubscribe : l.disconnect),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      final messenger = ScaffoldMessenger.of(context);
      final revoked = await AppScope.of(context).accounts.disconnect(account);
      if (!revoked) {
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 10),
            content: Text(l.revokeFailed(account.email)),
          ),
        );
      }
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
                leading: Icon(
                  a.kind == AccountKind.subscription
                      ? Icons.rss_feed
                      : Icons.account_circle_outlined,
                ),
                title: Text(a.name ?? a.email),
                subtitle: Text(switch (a.kind) {
                  AccountKind.google => 'Google',
                  AccountKind.microsoft => 'Microsoft',
                  AccountKind.icloud => 'iCloud',
                  AccountKind.caldav => 'CalDAV · ${Uri.parse(a.server!).host}',
                  AccountKind.subscription => l.subscribedFrom(
                    Uri.parse(a.email).host,
                  ),
                }),
                trailing: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (a.kind == AccountKind.caldav)
                      FutureBuilder(
                        future: accounts.mailsCancellations(a),
                        builder: (context, mails) => Tooltip(
                          message: l.mailCancellations,
                          child: Switch(
                            value: mails.data ?? false,
                            onChanged: mails.hasData
                                ? (on) => accounts.setMailCancellations(a, on)
                                : null,
                          ),
                        ),
                      ),
                    TextButton(
                      onPressed: () => _disconnect(a),
                      child: Text(
                        a.kind == AccountKind.subscription
                            ? l.unsubscribe
                            : l.disconnect,
                      ),
                    ),
                  ],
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
                    onPressed: !accounts.canConnect(kind) || _connecting != null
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
                FilledButton.icon(
                  onPressed: _connecting != null
                      ? null
                      : () => showCalDavSignIn(context),
                  icon: const Icon(Icons.add),
                  label: Text(l.connectCalDav),
                ),
                FilledButton.icon(
                  onPressed: _connecting != null
                      ? null
                      : () => showSubscribeDialog(context),
                  icon: const Icon(Icons.rss_feed),
                  label: Text(l.subscribeCalendar),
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
            if (!accounts.canConnect(AccountKind.google))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  accounts.usesGooglePlay
                      ? l.googleNeedsPlayServices
                      : l.googleNotConfigured,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            const SizedBox(height: 32),
            _MailAccounts(accounts: accounts),
          ],
        ),
      ),
    );
  }
}

/// The addresses Unitempo answers invitations from: the mail accounts on
/// their own servers, which can be edited here, and the iCloud Mail
/// addresses of the connected iCloud accounts.
class _MailAccounts extends StatefulWidget {
  const _MailAccounts({required this.accounts});

  final Accounts accounts;

  @override
  State<_MailAccounts> createState() => _MailAccountsState();
}

class _MailAccountsState extends State<_MailAccounts> {
  late Future<List<MailSender>> _senders;

  @override
  void initState() {
    super.initState();
    _load();
    widget.accounts.addListener(_reload);
  }

  @override
  void dispose() {
    widget.accounts.removeListener(_reload);
    super.dispose();
  }

  void _load() {
    _senders = widget.accounts.mailSenders();
  }

  void _reload() => setState(_load);

  Future<void> _remove(ServerMailAccount account) async {
    final l = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.removeMailAccountTitle(account.address)),
        content: Text(l.removeMailAccountBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.back),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.remove),
          ),
        ],
      ),
    );
    if (confirmed == true) await widget.accounts.removeMailAccount(account);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final accounts = widget.accounts;
    return FutureBuilder(
      future: _senders,
      builder: (context, snapshot) {
        final senders = snapshot.data ?? const <MailSender>[];
        final own = {for (final m in accounts.mailAccounts) m.address};
        final addresses = [for (final s in senders) s.account.address];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.mailAccounts, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(l.mailAccountsHelp, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            for (final m in accounts.mailAccounts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.mail_outline),
                title: Text(m.address),
                subtitle: Text(m.outgoing.host),
                trailing: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Tooltip(
                      message: l.watchInbox,
                      child: Switch(
                        value: m.watchInbox,
                        onChanged: (on) => accounts.watchInbox(m.address, on),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          showMailAccountDialog(context, editing: m),
                      child: Text(l.edit),
                    ),
                    TextButton(
                      onPressed: () => _remove(m),
                      child: Text(l.remove),
                    ),
                  ],
                ),
              ),
            for (final s in senders)
              if (!own.contains(s.account.address))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.mail_outline),
                  title: Text(s.account.address),
                  subtitle: Text(l.throughICloud),
                  trailing: Tooltip(
                    message: l.watchInbox,
                    child: Switch(
                      value: accounts.watchedICloudInboxes.contains(
                        s.account.address,
                      ),
                      onChanged: (on) =>
                          accounts.watchInbox(s.account.address, on),
                    ),
                  ),
                ),
            if (addresses.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                key: ValueKey(addresses.join(',')),
                initialValue: addresses.contains(accounts.defaultReplyAddress)
                    ? accounts.defaultReplyAddress
                    : null,
                decoration: InputDecoration(
                  labelText: l.defaultReplyAddress,
                  helperText: l.defaultReplyAddressHelp,
                  helperMaxLines: 3,
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem(value: null, child: Text(l.noDefault)),
                  for (final a in addresses)
                    DropdownMenuItem(value: a, child: Text(a)),
                ],
                onChanged: accounts.setDefaultReplyAddress,
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => showMailAccountDialog(context),
              icon: const Icon(Icons.add),
              label: Text(l.addMailAccount),
            ),
          ],
        );
      },
    );
  }
}
