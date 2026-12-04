// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:unitempo_core/unitempo_core.dart';

import 'google_play.dart';
import 'secret_store.dart';

/// A calendar account, or for [subscription] a calendar subscribed to by
/// URL, whose [ConnectedAccount.email] is the feed's address.
enum AccountKind { google, microsoft, icloud, caldav, subscription }

class ConnectedAccount {
  ConnectedAccount(
    this.kind,
    this.email,
    this.provider, {
    this.tokens,
    this.password,
    this.server,
    this.name,
  });

  final AccountKind kind;
  final String email;
  final CalendarProvider provider;

  /// The latest OAuth tokens, replaced on every refresh.
  OAuthTokens? tokens;

  /// An iCloud or CalDAV account's password.
  final String? password;

  /// A CalDAV account's server address.
  final String? server;

  /// A subscribed calendar's name, as its feed gives it.
  final String? name;
}

/// An address Unitempo can send mail from, with its password.
class MailSender {
  MailSender(this.account, this.password);

  final MailAccount account;
  final String password;
}

/// A mail account on its own servers, which answers invitations sent to
/// its address.
class ServerMailAccount {
  ServerMailAccount({
    required this.address,
    required this.outgoing,
    required this.incoming,
    String? username,
    required this.password,
    this.calendarId,
    this.watchInbox = false,
    Iterable<String> aliases = const [],
  }) : username = username ?? address,
       aliases = _aliases(aliases, address);

  factory ServerMailAccount.fromJson(Map<String, Object?> json) =>
      ServerMailAccount(
        address: json['address']! as String,
        outgoing: _server(json['outgoing']! as Map<String, Object?>),
        incoming: _server(json['incoming']! as Map<String, Object?>),
        username: json['username']! as String,
        password: json['password']! as String,
        calendarId: json['calendar'] as String?,
        watchInbox: json['watch'] == true,
        aliases: (json['aliases'] as List? ?? const []).cast<String>(),
      );

  final String address;
  final MailServer outgoing, incoming;
  final String username, password;

  /// Where invitations to [address] are added.
  final String? calendarId;

  /// Whether Unitempo looks for invitations in this account's inbox.
  final bool watchInbox;

  /// Other addresses whose mail arrives in this account, trimmed and lower
  /// case.
  final List<String> aliases;

  /// Whether [other] is this account's address or one of its aliases.
  bool owns(String other) {
    final lower = other.toLowerCase();
    return lower == address.toLowerCase() || aliases.contains(lower);
  }

  ServerMailAccount watching(bool on) => ServerMailAccount(
    address: address,
    outgoing: outgoing,
    incoming: incoming,
    username: username,
    password: password,
    calendarId: calendarId,
    watchInbox: on,
    aliases: aliases,
  );

  MailAccount get sending => sendingFrom(address);

  MailAccount sendingFrom(String from) => MailAccount(
    address: from,
    server: outgoing,
    username: username,
    incoming: incoming,
  );

  Map<String, Object?> toJson() => {
    'address': address,
    'outgoing': _serverJson(outgoing),
    'incoming': _serverJson(incoming),
    'username': username,
    'password': password,
    'calendar': ?calendarId,
    'watch': watchInbox,
    if (aliases.isNotEmpty) 'aliases': aliases,
  };
}

List<String> _aliases(Iterable<String> aliases, String address) => {
  for (final a in aliases)
    if (a.trim().toLowerCase() case final alias
        when alias.isNotEmpty && alias != address.trim().toLowerCase())
      alias,
}.toList();

MailServer _server(Map<String, Object?> json) => MailServer(
  host: json['host']! as String,
  port: json['port']! as int,
  security: MailSecurity.values.byName(json['security']! as String),
);

Map<String, Object?> _serverJson(MailServer server) => {
  'host': server.host,
  'port': server.port,
  'security': server.security.name,
};

typedef OpenBrowser = Future<void> Function(Uri url);

/// Signs in to a mail account's outgoing server, failing on a wrong
/// server or password.
typedef VerifyMail = Future<void> Function(
  MailAccount account,
  String password,
);

/// Sends one message from [account].
typedef SendMail = Future<void> Function(
  MailMessage message,
  MailAccount account,
  String password,
);

/// The connected calendar accounts, the mail accounts and the default reply
/// address. Everything is kept under one key of the secret store and
/// written whole on every change: the Linux keyring plugin keeps only the
/// key written last.
class Accounts extends ChangeNotifier {
  Accounts({
    required this.secrets,
    required this.clients,
    required this.openBrowser,
    this.httpClient,
    this.googlePlay,
    this.authenticateInSheet,
    VerifyMail? verifyMail,
    SendMail? sendMail,
    TimeLocale Function()? invitationLocale,
  }) : _verifyMail = verifyMail ?? SmtpSender().verify,
       _sendMail = sendMail ?? sendAndKeep,
       _invitationLocale = invitationLocale ?? (() => TimeLocale.en);

  final VerifyMail _verifyMail;
  final SendMail _sendMail;
  final TimeLocale Function() _invitationLocale;

  final SecretStore secrets;

  /// Carries requests to the services; null for the default client.
  final http.Client? httpClient;

  /// Google's authorization on Android; Google accounts sign in through it
  /// instead of the browser when it is set.
  final GooglePlayAuthorization? googlePlay;
  var _googlePlayAvailable = false;

  bool get usesGooglePlay => googlePlay != null;

  Future<void> staleGrantsRevoked = Future.value();

  /// Shows a provider's sign-in page in a sheet and returns the URL it
  /// redirected to: how a client with a redirect URI signs in, on iOS.
  final Future<Uri> Function(Uri url, Uri redirect)? authenticateInSheet;

  /// Whether this device has Play services, read once at [load].
  bool get googlePlayAvailable => _googlePlayAvailable;

  bool canConnect(AccountKind kind) =>
      kind == AccountKind.google && usesGooglePlay
      ? _googlePlayAvailable
      : clients.containsKey(kind);

  /// The OAuth client for each kind of account this build can connect.
  final Map<AccountKind, OAuthClient> clients;
  final OpenBrowser openBrowser;

  var _accounts = <ConnectedAccount>[];
  var _mail = <ServerMailAccount>[];
  String? _defaultReplyAddress;
  var _watchedICloud = <String>{};

  /// The iCloud Mail addresses whose inboxes Unitempo looks in.
  Set<String> get watchedICloudInboxes => _watchedICloud;

  List<ServerMailAccount> get mailAccounts => _mail;

  /// The address of the mail account that owns [address] or has it as an
  /// alias, or null.
  String? ownerOf(String address) =>
      _mail.where((m) => m.owns(address)).firstOrNull?.address;

  /// The address answers go from when the invited address is not one of
  /// the user's.
  String? get defaultReplyAddress => _defaultReplyAddress;

  List<ConnectedAccount> get accounts => _accounts;
  List<CalendarProvider> get providers => [
    for (final a in _accounts) a.provider,
  ];

  Future<void> load() async {
    _googlePlayAvailable = await googlePlay?.available() ?? false;
    final stored = await secrets.read(_key);
    final decoded = stored == null ? null : jsonDecode(stored);
    final (entries, mail, defaultReply) = switch (decoded) {
      {'calendars': final List calendars} => (
        calendars.cast<Map<String, Object?>>(),
        (decoded['mail'] as List? ?? const []).cast<Map<String, Object?>>(),
        decoded['defaultReply'] as String?,
      ),
      final List calendars => (
        calendars.cast<Map<String, Object?>>(),
        const <Map<String, Object?>>[],
        null,
      ),
      _ => (
        const <Map<String, Object?>>[],
        const <Map<String, Object?>>[],
        null,
      ),
    };
    _mail = [for (final m in mail) ServerMailAccount.fromJson(m)];
    _defaultReplyAddress = defaultReply;
    _watchedICloud = switch (decoded) {
      {'watchICloud': final List watched} => {...watched.cast<String>()},
      _ => {},
    };
    _accounts = [
      for (final entry in entries)
        switch (AccountKind.values.asNameMap()[entry['kind']]) {
          AccountKind.icloud => _icloud(
            entry['email']! as String,
            entry['password']! as String,
          ),
          AccountKind.caldav => _caldav(
            entry['server']! as String,
            entry['email']! as String,
            entry['password']! as String,
            mailCancellations: entry['mailCancellations'] as bool?,
          ),
          AccountKind.subscription => _subscription(
            entry['email']! as String,
            entry['name'] as String?,
          ),
          AccountKind.google when usesGooglePlay => _playAccount(
            entry['email']! as String,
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
    if (usesGooglePlay) {
      staleGrantsRevoked = _revokeStaleGrants([
        for (final entry in entries)
          if (entry case {
            'kind': 'google',
            'tokens': {'refreshToken': final String refreshToken},
          })
            refreshToken,
      ]);
      await googlePlay!.listenForLateGrants(_addLateGrant);
    }
  }

  Future<void> _revokeStaleGrants(List<String> refreshTokens) async {
    if (refreshTokens.isEmpty) return;
    try {
      for (final token in refreshTokens) {
        await revokeOAuthToken(
          GoogleCalendarProvider.revocationEndpoint,
          token,
          httpClient: httpClient,
        );
      }
    } on Exception {
      return;
    }
    await _save();
  }

  Future<void> _addLateGrant(GoogleGrant grant) async {
    try {
      await _addGrant(grant);
    } on Exception {
      return;
    }
  }

  /// Signs in through the browser, or through [authenticateInSheet] for a
  /// client with a redirect URI; [doneHtml] is the page the browser shows
  /// once it hands the sign-in back.
  Future<void> connect(
    AccountKind kind, {
    Future<void>? cancel,
    String? doneHtml,
    Future<void> Function()? beforeExchange,
  }) async {
    if (kind == AccountKind.google && googlePlay != null) {
      return _connectThroughPlay(googlePlay!);
    }
    final client = clients[kind]!;
    final tokens = switch (client.redirectUri) {
      final redirect? => await signInWithRedirect(
        client,
        redirectUri: redirect,
        authenticate: (url) => authenticateInSheet!(url, redirect),
        httpClient: httpClient,
      ),
      null => await signInWithLoopback(
        client,
        openBrowser: openBrowser,
        cancel: cancel,
        doneHtml: doneHtml,
        beforeExchange: beforeExchange,
        httpClient: httpClient,
      ),
    };
    Future<String> token() async => tokens.accessToken;
    final email = await switch (kind) {
      AccountKind.icloud || AccountKind.caldav || AccountKind.subscription =>
        throw ArgumentError('not signed in through the browser'),
      AccountKind.google => GoogleCalendarProvider(
        accountId: '',
        accessToken: token,
        httpClient: httpClient,
      ).primaryCalendarId(),
      AccountKind.microsoft => MicrosoftCalendarProvider(
        accountId: '',
        accessToken: token,
        httpClient: httpClient,
      ).accountAddress(),
    };
    _replace(_account(kind, email, tokens));
    await _save();
    notifyListeners();
  }

  Future<void> _connectThroughPlay(GooglePlayAuthorization play) async {
    await _addGrant(
      await play.authorize(prompt: true) ??
          (throw const OAuthException('not_authorized')),
    );
  }

  Future<void> _addGrant(GoogleGrant grant) async {
    final email =
        grant.account ??
        await GoogleCalendarProvider(
          accountId: '',
          accessToken: () async => grant.token,
          httpClient: httpClient,
        ).primaryCalendarId();
    _replace(_playAccount(email));
    await _save();
    notifyListeners();
  }

  /// A Google account whose tokens Play services keeps.
  ConnectedAccount _playAccount(String email) {
    String? held;
    return ConnectedAccount(
      AccountKind.google,
      email,
      GoogleCalendarProvider(
        accountId: email,
        accessToken: () async => held ??=
            (await googlePlay!.authorize(email: email, prompt: false))?.token ??
            (throw const OAuthException('not_authorized')),
        rejectToken: (token) {
          if (held == token) held = null;
          return googlePlay!.clearToken(token);
        },
        httpClient: httpClient,
      ),
    );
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

  /// Signs in to a CalDAV server, whose address may leave out `https://`,
  /// and keeps the account only once the server accepts the login.
  Future<void> connectCalDav(
    String server,
    String username,
    String password,
  ) async {
    var address = server.trim();
    if (!address.contains('://')) address = 'https://$address';
    if (!address.endsWith('/')) address = '$address/';
    final user = username.trim();
    final before = _accounts
        .where((a) => a.kind == AccountKind.caldav && a.email == user)
        .firstOrNull;
    final account = _caldav(
      address,
      user,
      password,
      mailCancellations:
          (before?.provider as CalDavCalendarProvider?)?.mailCancellations,
    );
    await account.provider.listCalendars();
    _replace(account);
    await _save();
    notifyListeners();
  }

  ConnectedAccount _caldav(
    String server,
    String username,
    String password, {
    bool? mailCancellations,
  }) => ConnectedAccount(
    AccountKind.caldav,
    username,
    CalDavCalendarProvider(
      accountId: username,
      password: password,
      server: Uri.parse(server),
      httpClient: httpClient,
      outbox: _MailAccountsOutbox(this),
      mailCancellations: mailCancellations,
      otherAddresses: _addresses,
    ),
    password: password,
    server: server,
  );

  void _replace(ConnectedAccount account) => _accounts = [
    for (final a in _accounts)
      if (!(a.kind == account.kind && a.email == account.email)) a,
    account,
  ];

  /// Subscribes to the iCalendar feed at [address] (`webcal://` or
  /// `https://`), and keeps it only once it holds a calendar.
  Future<void> subscribe(String address) async {
    final feed = SubscribedCalendarProvider(
      url: address,
      httpClient: httpClient,
    );
    await feed.verify();
    final name = (await feed.listCalendars()).single.name;
    _replace(_subscription(feed.accountId, name, provider: feed));
    await _save();
    notifyListeners();
  }

  ConnectedAccount _subscription(
    String url,
    String? name, {
    SubscribedCalendarProvider? provider,
  }) => ConnectedAccount(
    AccountKind.subscription,
    url,
    provider ?? SubscribedCalendarProvider(url: url, httpClient: httpClient),
    name: name,
  );

  /// Every address of the user's mail and calendar accounts.
  List<String> _addresses() => [
    for (final m in _mail) ...[m.address, ...m.aliases],
    for (final a in _accounts) a.email,
  ];

  ConnectedAccount _icloud(String appleId, String password) => ConnectedAccount(
    AccountKind.icloud,
    appleId,
    ICloudCalendarProvider(
      accountId: appleId,
      password: password,
      httpClient: httpClient,
      otherAddresses: _addresses,
    ),
    password: password,
  );

  /// Signs in to [account]'s outgoing server, then keeps it, replacing an
  /// account with the same address.
  Future<void> addMailAccount(ServerMailAccount account) async {
    await _verifyMail(account.sending, account.password);
    _mail = [
      for (final m in _mail)
        if (m.address.toLowerCase() != account.address.toLowerCase()) m,
      account,
    ];
    await _save();
    notifyListeners();
  }

  Future<void> removeMailAccount(ServerMailAccount account) async {
    _mail = [
      for (final m in _mail)
        if (m != account) m,
    ];
    if (_defaultReplyAddress?.toLowerCase() == account.address.toLowerCase()) {
      _defaultReplyAddress = null;
    }
    await _save();
    notifyListeners();
  }

  /// Switches looking for invitations in [address]'s inbox on or off: a
  /// mail account's, or an iCloud Mail address's.
  Future<void> watchInbox(String address, bool on) async {
    final account = _mail
        .where((m) => m.address.toLowerCase() == address.toLowerCase())
        .firstOrNull;
    if (account != null) {
      _mail = [for (final m in _mail) m == account ? m.watching(on) : m];
    } else if (on) {
      _watchedICloud = {..._watchedICloud, address};
    } else {
      _watchedICloud = {
        for (final a in _watchedICloud)
          if (a != address) a,
      };
    }
    await _save();
    notifyListeners();
  }

  /// Whether a meeting cancelled in the CalDAV [account] is also mailed to
  /// its attendees.
  Future<bool> mailsCancellations(ConnectedAccount account) =>
      (account.provider as CalDavCalendarProvider).mailsCancellations();

  Future<void> setMailCancellations(ConnectedAccount account, bool on) async {
    (account.provider as CalDavCalendarProvider).mailCancellations = on;
    await _save();
    notifyListeners();
  }

  Future<void> setDefaultReplyAddress(String? address) async {
    _defaultReplyAddress = address;
    await _save();
    notifyListeners();
  }

  /// The addresses answers can be sent from: the mail accounts on their own
  /// servers, then each connected iCloud account's iCloud Mail addresses.
  /// An iCloud account iCloud cannot reach just now offers none.
  Future<List<MailSender>> mailSenders() async {
    final perAccount = await Future.wait([
      for (final a in _accounts)
        if (a.provider case final ICloudCalendarProvider icloud)
          icloud.mailAddresses().then(
            (addresses) => [
              for (final address in addresses)
                if (isICloudMailAddress(address))
                  MailSender(
                    MailAccount(
                      address: address,
                      server: iCloudMailServer,
                      incoming: iCloudMailIncoming,
                    ),
                    a.password!,
                  ),
            ],
            onError: (Object _) => <MailSender>[],
          ),
    ]);
    return [
      for (final m in _mail) ...[
        MailSender(m.sending, m.password),
        for (final alias in m.aliases)
          MailSender(m.sendingFrom(alias), m.password),
      ],
      for (final senders in perAccount) ...senders,
    ];
  }

  /// Forgets [account], and revokes its grant where the provider has a
  /// revocation endpoint. False when that revocation failed: the account is
  /// forgotten here, but its grant stands at the provider.
  bool revokesOnDisconnect(ConnectedAccount account) =>
      account.kind == AccountKind.google && usesGooglePlay ||
      clients[account.kind]?.revocationEndpoint != null &&
          account.tokens != null;

  Future<bool> disconnect(ConnectedAccount account) async {
    _accounts = [
      for (final a in _accounts)
        if (a != account) a,
    ];
    await _save();
    notifyListeners();
    if (!revokesOnDisconnect(account)) return true;
    if (account.kind == AccountKind.google && googlePlay != null) {
      try {
        await googlePlay!.revoke(account.email);
        return true;
      } on Exception {
        return false;
      }
    }
    try {
      await revokeOAuthToken(
        clients[account.kind]!.revocationEndpoint!,
        account.tokens!.refreshToken,
        httpClient: httpClient,
      );
      return true;
    } on Exception {
      return false;
    }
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
      AccountKind.icloud || AccountKind.caldav || AccountKind.subscription =>
        throw ArgumentError('not signed in through the browser'),
    }, tokens: tokens);
  }

  Future<void> _save() => secrets.write(
    _key,
    jsonEncode({
      'calendars': [
        for (final a in _accounts)
          {
            'kind': a.kind.name,
            'email': a.email,
            if (a.tokens case final tokens?) 'tokens': tokens.toJson(),
            'password': ?a.password,
            'server': ?a.server,
            'name': ?a.name,
            if (a.kind == AccountKind.caldav)
              'mailCancellations':
                  ?(a.provider as CalDavCalendarProvider).mailCancellations,
          },
      ],
      'mail': [for (final m in _mail) m.toJson()],
      'defaultReply': ?_defaultReplyAddress,
      'watchICloud': [..._watchedICloud],
    }),
  );
}

const _key = 'accounts';

/// Sends a CalDAV server's cancellations from the mail account with the
/// organizer's address.
class _MailAccountsOutbox implements MailOutbox {
  _MailAccountsOutbox(this._accounts);

  final Accounts _accounts;

  ServerMailAccount? _account(String address) =>
      _accounts._mail.where((m) => m.owns(address)).firstOrNull;

  @override
  bool sendsFrom(String address) => _account(address) != null;

  @override
  Future<void> send(MailMessage message) {
    final account = _account(message.from)!;
    return _accounts._sendMail(
      message,
      account.sendingFrom(message.from),
      account.password,
    );
  }

  @override
  TimeLocale get locale => _accounts._invitationLocale();
}
