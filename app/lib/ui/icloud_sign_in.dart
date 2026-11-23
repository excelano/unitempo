// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';

final _appleAccount = Uri.parse('https://account.apple.com/');

/// Asks for an Apple Account email and an app-specific password, and closes
/// once iCloud has accepted them.
Future<void> showICloudSignIn(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _ICloudSignIn());

class _ICloudSignIn extends StatefulWidget {
  const _ICloudSignIn();

  @override
  State<_ICloudSignIn> createState() => _ICloudSignInState();
}

class _ICloudSignInState extends State<_ICloudSignIn> {
  final _appleId = TextEditingController();
  final _password = TextEditingController();
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _appleId.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _complete =>
      _appleId.text.contains('@') && _password.text.trim().isNotEmpty;

  Future<void> _connect() async {
    final l = context.l10n;
    final accounts = AppScope.of(context).accounts;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await accounts.connectICloud(_appleId.text, _password.text);
      navigator.pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ProviderException && e.statusCode == 401
            ? l.icloudRefused
            : l.signInFailed('$e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(l.icloudSignInTitle),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: AutofillGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.icloudPasswordHelp, style: theme.textTheme.bodySmall),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () =>
                        AppScope.of(context).accounts
                            .openBrowser(_appleAccount),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: Text(l.openAppleAccount),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _appleId,
                  enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.username],
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: l.appleId,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  enabled: !_busy,
                  obscureText: true,
                  autofillHints: const [AutofillHints.password],
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: l.appSpecificPassword,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) {
                    if (_complete && !_busy) _connect();
                  },
                ),
                if (_error case final error?) ...[
                  const SizedBox(height: 12),
                  Text(
                    error,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _complete && !_busy ? _connect : null,
          child: _busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l.connect),
        ),
      ],
    );
  }
}
