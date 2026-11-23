// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:unitempo_core/unitempo_core.dart';

/// A calendar's name, with its account beside it when several accounts are
/// connected and the name does not already show it.
String calendarLabel(Calendar calendar, {required bool manyAccounts}) =>
    manyAccounts && calendar.name != calendar.accountId
    ? '${calendar.name} · ${calendar.accountId}'
    : calendar.name;
