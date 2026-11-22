// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/widgets.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// User preferences, held in memory.
class Settings extends ChangeNotifier {
  Locale? _appLocale;
  TimeLocale? _invitationLocale;
  bool _courtesyLine = true;

  /// Null follows the system language.
  Locale? get appLocale => _appLocale;
  set appLocale(Locale? value) => _set(() => _appLocale = value);

  /// Null follows the app language.
  TimeLocale? get invitationLocale => _invitationLocale;
  set invitationLocale(TimeLocale? value) =>
      _set(() => _invitationLocale = value);

  bool get courtesyLine => _courtesyLine;
  set courtesyLine(bool value) => _set(() => _courtesyLine = value);

  void _set(VoidCallback change) {
    change();
    notifyListeners();
  }
}
