// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:unitempo_core/unitempo_core.dart';

/// A calendar's name, with its account beside it when several accounts are
/// connected and the name does not already show it.
String calendarLabel(Calendar calendar, {required bool manyAccounts}) =>
    manyAccounts && calendar.name != calendar.accountId
    ? '${calendar.name} · ${accountLabel(calendar.accountId)}'
    : calendar.name;

/// An account as it is shown: its address, or for a subscribed calendar,
/// whose account is the feed's URL, the feed's host.
String accountLabel(String accountId) => switch (Uri.tryParse(accountId)) {
  Uri(scheme: 'https' || 'http', :final host) => host,
  _ => accountId,
};
