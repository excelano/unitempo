// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'secret_store.dart';

enum AccountKind { google }

class ConnectedAccount {
  const ConnectedAccount(this.kind, this.email, this.provider);

  final AccountKind kind;
  final String email;
  final CalendarProvider provider;
}

typedef OpenBrowser = Future<void> Function(Uri url);

/// The connected accounts, with their tokens in the secret store and
/// nothing else kept.
class Accounts extends ChangeNotifier {
  Accounts({
    required this.secrets,
    required this.googleClient,
    required this.openBrowser,
  });

  final SecretStore secrets;

  /// Null when the build carries no Google client.
  final OAuthClient? googleClient;
  final OpenBrowser openBrowser;

  var _accounts = <ConnectedAccount>[];

  List<ConnectedAccount> get accounts => _accounts;
  List<CalendarProvider> get providers => [
    for (final a in _accounts) a.provider,
  ];

  Future<void> load() async {
    final index = await secrets.read(_indexKey);
    final entries = index == null
        ? const <Map<String, Object?>>[]
        : (jsonDecode(index) as List).cast<Map<String, Object?>>();
    final loaded = <ConnectedAccount>[];
    for (final entry in entries) {
      final kind = AccountKind.values.byName(entry['kind']! as String);
      final email = entry['email']! as String;
      final tokens = await secrets.read(_tokensKey(kind, email));
      if (tokens == null || googleClient == null) continue;
      loaded.add(
        _account(
          kind,
          email,
          OAuthTokens.fromJson(jsonDecode(tokens) as Map<String, Object?>),
        ),
      );
    }
    _accounts = loaded;
    notifyListeners();
  }

  Future<void> connectGoogle({Future<void>? cancel}) async {
    final client = googleClient!;
    final tokens = await signInWithLoopback(
      client,
      openBrowser: openBrowser,
      cancel: cancel,
    );
    final probe = GoogleCalendarProvider(
      accountId: '',
      accessToken: () async => tokens.accessToken,
    );
    final email = await probe.primaryCalendarId();
    await _saveTokens(AccountKind.google, email, tokens);
    _accounts = [
      for (final a in _accounts)
        if (!(a.kind == AccountKind.google && a.email == email)) a,
      _account(AccountKind.google, email, tokens),
    ];
    await _saveIndex();
    notifyListeners();
  }

  Future<void> disconnect(ConnectedAccount account) async {
    await secrets.delete(_tokensKey(account.kind, account.email));
    _accounts = [
      for (final a in _accounts)
        if (a != account) a,
    ];
    await _saveIndex();
    notifyListeners();
  }

  ConnectedAccount _account(
    AccountKind kind,
    String email,
    OAuthTokens tokens,
  ) {
    final session = OAuthSession(
      googleClient!,
      tokens,
      onRefresh: (fresh) => _saveTokens(kind, email, fresh),
    );
    return ConnectedAccount(
      kind,
      email,
      GoogleCalendarProvider(
        accountId: email,
        accessToken: session.accessToken,
      ),
    );
  }

  Future<void> _saveTokens(
    AccountKind kind,
    String email,
    OAuthTokens tokens,
  ) => secrets.write(_tokensKey(kind, email), jsonEncode(tokens.toJson()));

  Future<void> _saveIndex() => secrets.write(
    _indexKey,
    jsonEncode([
      for (final a in _accounts) {'kind': a.kind.name, 'email': a.email},
    ]),
  );
}

const _indexKey = 'accounts';

String _tokensKey(AccountKind kind, String email) =>
    'tokens:${kind.name}:$email';
