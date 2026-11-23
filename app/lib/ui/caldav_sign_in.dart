// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';

/// Asks for a CalDAV server's address, a user name and a password, and
/// closes once the server has accepted them.
Future<void> showCalDavSignIn(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _CalDavSignIn());

class _CalDavSignIn extends StatefulWidget {
  const _CalDavSignIn();

  @override
  State<_CalDavSignIn> createState() => _CalDavSignInState();
}

class _CalDavSignInState extends State<_CalDavSignIn> {
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _complete =>
      _server.text.trim().isNotEmpty &&
      _user.text.trim().isNotEmpty &&
      _password.text.isNotEmpty;

  Future<void> _connect() async {
    final l = context.l10n;
    final accounts = AppScope.of(context).accounts;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await accounts.connectCalDav(_server.text, _user.text, _password.text);
      navigator.pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ProviderException && e.statusCode == 401
            ? l.calDavRefused
            : l.signInFailed('$e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    TextField field(
      TextEditingController controller,
      String label, {
      bool secret = false,
      bool first = false,
      TextInputType? keyboard,
    }) => TextField(
      controller: controller,
      autofocus: first,
      enabled: !_busy,
      obscureText: secret,
      autocorrect: false,
      enableSuggestions: !secret,
      keyboardType: keyboard,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) {
        if (_complete && !_busy) _connect();
      },
    );
    return AlertDialog(
      title: Text(l.calDavTitle),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.calDavHelp, style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              field(
                _server,
                l.calDavServer,
                first: true,
                keyboard: TextInputType.url,
              ),
              const SizedBox(height: 12),
              field(_user, l.calDavUser),
              const SizedBox(height: 12),
              field(_password, l.password, secret: true),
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
