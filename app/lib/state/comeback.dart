// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/widgets.dart';

/// Calls [callback] each time the app comes back to the front. Its first
/// appearance, when the window opens, is not a coming back.
AppLifecycleListener onComeBack(VoidCallback callback) {
  var appeared = false;
  return AppLifecycleListener(
    onResume: () {
      if (appeared) callback();
      appeared = true;
    },
  );
}
