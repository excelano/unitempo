// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';

import '../app.dart';

/// Runs a provider call, telling the user when it fails; true on success.
Future<bool> attempt(
  BuildContext context,
  Future<void> Function() action,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  try {
    await action();
    return true;
  } on Object catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(l.actionFailed('$e'))));
    return false;
  }
}
