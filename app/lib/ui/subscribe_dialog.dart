// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';

/// Asks for a calendar feed's address, and closes once the feed is
/// subscribed to.
Future<void> showSubscribeDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _Subscribe());

class _Subscribe extends StatefulWidget {
  const _Subscribe();

  @override
  State<_Subscribe> createState() => _SubscribeState();
}

class _SubscribeState extends State<_Subscribe> {
  final _address = TextEditingController();
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  bool get _complete => _address.text.trim().isNotEmpty;

  Future<void> _subscribe() async {
    final l = context.l10n;
    final accounts = AppScope.of(context).accounts;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await accounts.subscribe(_address.text);
      navigator.pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (e) {
          ProviderException(statusCode: 404 || 410 || 422) ||
          FormatException() => l.noCalendarAtAddress,
          _ => l.subscribeFailed('$e'),
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(l.subscribeCalendar),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.subscribeHelp, style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              TextField(
                controller: _address,
                autofocus: true,
                enabled: !_busy,
                autocorrect: false,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: l.calendarAddress,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) {
                  if (_complete && !_busy) _subscribe();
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
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _complete && !_busy ? _subscribe : null,
          child: _busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l.subscribe),
        ),
      ],
    );
  }
}
