// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'secret_store.dart';

enum AccountKind { google, microsoft }

class ConnectedAccount {
  ConnectedAccount(this.kind, this.email, this.provider, this.tokens);

  final AccountKind kind;
  final String email;
  final CalendarProvider provider;

  /// The latest tokens, replaced on every refresh.
  OAuthTokens tokens;
}

typedef OpenBrowser = Future<void> Function(Uri url);

/// The connected accounts. Every account and its tokens are kept under one
/// key of the secret store and written whole on every change: the Linux
/// keyring plugin keeps only the key written last.
class Accounts extends ChangeNotifier {
  Accounts({
    required this.secrets,
    required this.clients,
    required this.openBrowser,
  });

  final SecretStore secrets;

  /// The OAuth client for each kind of account this build can connect.
  final Map<AccountKind, OAuthClient> clients;
  final OpenBrowser openBrowser;

  var _accounts = <ConnectedAccount>[];

  List<ConnectedAccount> get accounts => _accounts;
  List<CalendarProvider> get providers => [
    for (final a in _accounts) a.provider,
  ];

  Future<void> load() async {
    final stored = await secrets.read(_key);
    final entries = stored == null
        ? const <Map<String, Object?>>[]
        : (jsonDecode(stored) as List).cast<Map<String, Object?>>();
    _accounts = [
      for (final entry in entries)
        if (AccountKind.values.asNameMap()[entry['kind']] case final kind?
            when clients.containsKey(kind))
          _account(
            kind,
            entry['email']! as String,
            OAuthTokens.fromJson(entry['tokens']! as Map<String, Object?>),
          ),
    ];
    notifyListeners();
  }

  /// Signs in through the browser; [doneHtml] is the page the browser
  /// shows once it hands the sign-in back.
  Future<void> connect(
    AccountKind kind, {
    Future<void>? cancel,
    String? doneHtml,
    Future<void> Function()? beforeExchange,
  }) async {
    final tokens = await signInWithLoopback(
      clients[kind]!,
      openBrowser: openBrowser,
      cancel: cancel,
      doneHtml: doneHtml,
      beforeExchange: beforeExchange,
    );
    Future<String> token() async => tokens.accessToken;
    final email = await switch (kind) {
      AccountKind.google => GoogleCalendarProvider(
        accountId: '',
        accessToken: token,
      ).primaryCalendarId(),
      AccountKind.microsoft => MicrosoftCalendarProvider(
        accountId: '',
        accessToken: token,
      ).accountAddress(),
    };
    _accounts = [
      for (final a in _accounts)
        if (!(a.kind == kind && a.email == email)) a,
      _account(kind, email, tokens),
    ];
    await _save();
    notifyListeners();
  }

  Future<void> disconnect(ConnectedAccount account) async {
    _accounts = [
      for (final a in _accounts)
        if (a != account) a,
    ];
    await _save();
    notifyListeners();
  }

  ConnectedAccount _account(
    AccountKind kind,
    String email,
    OAuthTokens tokens,
  ) {
    late final ConnectedAccount account;
    final session = OAuthSession(
      clients[kind]!,
      tokens,
      onRefresh: (fresh) {
        account.tokens = fresh;
        return _save();
      },
    );
    return account = ConnectedAccount(kind, email, switch (kind) {
      AccountKind.google => GoogleCalendarProvider(
        accountId: email,
        accessToken: session.accessToken,
      ),
      AccountKind.microsoft => MicrosoftCalendarProvider(
        accountId: email,
        accessToken: session.accessToken,
      ),
    }, tokens);
  }

  Future<void> _save() => secrets.write(
    _key,
    jsonEncode([
      for (final a in _accounts)
        {'kind': a.kind.name, 'email': a.email, 'tokens': a.tokens.toJson()},
    ]),
  );
}

const _key = 'accounts';
