// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:unitempo_core/unitempo_core.dart';

import 'secret_store.dart';

enum AccountKind { google, microsoft, icloud }

class ConnectedAccount {
  ConnectedAccount(
    this.kind,
    this.email,
    this.provider, {
    this.tokens,
    this.password,
  });

  final AccountKind kind;
  final String email;
  final CalendarProvider provider;

  /// The latest OAuth tokens, replaced on every refresh.
  OAuthTokens? tokens;

  /// An iCloud account's app-specific password.
  final String? password;
}

/// An address Unitempo can send mail from, with its password.
class MailSender {
  MailSender(this.account, this.password);

  final MailAccount account;
  final String password;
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
    this.httpClient,
  });

  final SecretStore secrets;

  /// Carries iCloud's requests; null for the default client.
  final http.Client? httpClient;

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
        switch (AccountKind.values.asNameMap()[entry['kind']]) {
          AccountKind.icloud => _icloud(
            entry['email']! as String,
            entry['password']! as String,
          ),
          final kind? when clients.containsKey(kind) => _account(
            kind,
            entry['email']! as String,
            OAuthTokens.fromJson(entry['tokens']! as Map<String, Object?>),
          ),
          _ => null,
        },
    ].nonNulls.toList();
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
      AccountKind.icloud => throw ArgumentError('iCloud signs in by password'),
      AccountKind.google => GoogleCalendarProvider(
        accountId: '',
        accessToken: token,
      ).primaryCalendarId(),
      AccountKind.microsoft => MicrosoftCalendarProvider(
        accountId: '',
        accessToken: token,
      ).accountAddress(),
    };
    _replace(_account(kind, email, tokens));
    await _save();
    notifyListeners();
  }

  /// Signs in to iCloud with an Apple ID and an app-specific password, and
  /// keeps the account only once iCloud accepts them.
  Future<void> connectICloud(String appleId, String password) async {
    final account = _icloud(
      appleId.trim().toLowerCase(),
      password.trim().split(RegExp(r'\s+')).join('-'),
    );
    await (account.provider as ICloudCalendarProvider).verify();
    _replace(account);
    await _save();
    notifyListeners();
  }

  void _replace(ConnectedAccount account) => _accounts = [
    for (final a in _accounts)
      if (!(a.kind == account.kind && a.email == account.email)) a,
    account,
  ];

  ConnectedAccount _icloud(String appleId, String password) => ConnectedAccount(
    AccountKind.icloud,
    appleId,
    ICloudCalendarProvider(
      accountId: appleId,
      password: password,
      httpClient: httpClient,
    ),
    password: password,
  );

  /// The addresses answers can be sent from: each connected iCloud
  /// account's iCloud Mail addresses. An account iCloud cannot reach just
  /// now offers none.
  Future<List<MailSender>> mailSenders() async {
    final perAccount = await Future.wait([
      for (final a in _accounts)
        if (a.provider case final ICloudCalendarProvider icloud)
          icloud.mailAddresses().then(
            (addresses) => [
              for (final address in addresses)
                if (isICloudMailAddress(address))
                  MailSender(
                    MailAccount(address: address, server: iCloudMailServer),
                    a.password!,
                  ),
            ],
            onError: (Object _) => <MailSender>[],
          ),
    ]);
    return [for (final senders in perAccount) ...senders];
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
      AccountKind.icloud => throw ArgumentError('iCloud signs in by password'),
    }, tokens: tokens);
  }

  Future<void> _save() => secrets.write(
    _key,
    jsonEncode([
      for (final a in _accounts)
        {
          'kind': a.kind.name,
          'email': a.email,
          if (a.tokens case final tokens?) 'tokens': tokens.toJson(),
          'password': ?a.password,
        },
    ]),
  );
}

const _key = 'accounts';
