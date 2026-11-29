// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'pkce.dart';

/// An OAuth 2.0 public client registered with a provider.
final class OAuthClient {
  const OAuthClient({
    required this.authorizationEndpoint,
    required this.tokenEndpoint,
    this.revocationEndpoint,
    required this.clientId,
    this.clientSecret,
    required this.scopes,
    this.extraAuthorizationParameters = const {},
    this.loopbackHost = '127.0.0.1',
    this.redirectUri,
  });

  final Uri authorizationEndpoint, tokenEndpoint;

  /// Where a token is revoked (RFC 7009); null for a provider that has no
  /// such endpoint for public clients.
  final Uri? revocationEndpoint;
  final String clientId;

  /// Google's desktop clients have one; it ships inside every copy of the
  /// app, so it is not confidential.
  final String? clientSecret;
  final List<String> scopes;
  final Map<String, String> extraAuthorizationParameters;

  /// The host the desktop redirect names. The listener is on 127.0.0.1
  /// either way; Entra accepts any port only on `localhost`.
  final String loopbackHost;

  /// Where the provider sends the sign-in back on iOS, under a URL scheme
  /// the app watches; null signs in through the loopback listener.
  final Uri? redirectUri;
}

final class OAuthTokens {
  const OAuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  factory OAuthTokens.fromJson(Map<String, Object?> json) => OAuthTokens(
    accessToken: json['accessToken']! as String,
    refreshToken: json['refreshToken']! as String,
    expiresAt: DateTime.parse(json['expiresAt']! as String),
  );

  final String accessToken, refreshToken;
  final DateTime expiresAt;

  /// True from five minutes before the access token's expiry.
  bool isExpired(DateTime nowUtc) =>
      !nowUtc.isBefore(expiresAt.subtract(const Duration(minutes: 5)));

  Map<String, Object?> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
  };
}

final class OAuthException implements Exception {
  const OAuthException(this.code, [this.description]);

  final String code;
  final String? description;

  @override
  String toString() =>
      'OAuthException: $code${description == null ? '' : ' ($description)'}';
}

/// Signs in through the system browser with a loopback redirect to a free
/// port, and PKCE. [openBrowser] shows the provider's
/// page; the provider then redirects the browser back here. Completing
/// [cancel] stops waiting for it. [beforeExchange], when given, is awaited
/// between the redirect and the code exchange: Android blocks a background
/// app's network, and the app is in the background until the browser hands
/// it back.
Future<OAuthTokens> signInWithLoopback(
  OAuthClient client, {
  required Future<void> Function(Uri url) openBrowser,
  http.Client? httpClient,
  DateTime Function()? now,
  Duration timeout = const Duration(minutes: 5),
  Future<void>? cancel,
  String? doneHtml,
  Future<void> Function()? beforeExchange,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  try {
    final request = _AuthorizationRequest(
      client,
      Uri.parse('http://${client.loopbackHost}:${server.port}/'),
    );
    final callback = _awaitCallback(server, doneHtml).timeout(timeout);
    await openBrowser(request.url);
    final params = await Future.any([
      callback,
      if (cancel != null)
        cancel.then<Map<String, String>>(
          (_) => throw const OAuthException('cancelled'),
        ),
    ]);
    final code = request.codeFrom(params);
    await beforeExchange?.call();
    return await request.exchange(code, httpClient, now);
  } finally {
    await server.close(force: true);
  }
}

/// Signs in with PKCE through [authenticate], which shows the provider's
/// page and returns the URL the provider sent back to [redirectUri]: on iOS,
/// a web authentication session watching the redirect's scheme.
Future<OAuthTokens> signInWithRedirect(
  OAuthClient client, {
  required Uri redirectUri,
  required Future<Uri> Function(Uri url) authenticate,
  http.Client? httpClient,
  DateTime Function()? now,
}) async {
  final request = _AuthorizationRequest(client, redirectUri);
  final callback = await authenticate(request.url);
  final code = request.codeFrom(callback.queryParameters);
  return request.exchange(code, httpClient, now);
}

/// One authorization code request: its PKCE verifier and state, the URL that
/// starts it, and the exchange of the code it brings back.
final class _AuthorizationRequest {
  _AuthorizationRequest(this.client, this.redirectUri);

  final OAuthClient client;
  final Uri redirectUri;
  final verifier = generatePkceVerifier();
  final state = randomUrlSafe(24);

  Uri get url => client.authorizationEndpoint.replace(
    queryParameters: {
      ...client.authorizationEndpoint.queryParameters,
      'client_id': client.clientId,
      'redirect_uri': redirectUri.toString(),
      'response_type': 'code',
      'scope': client.scopes.join(' '),
      'code_challenge': pkceChallenge(verifier),
      'code_challenge_method': 'S256',
      'state': state,
      ...client.extraAuthorizationParameters,
    },
  );

  String codeFrom(Map<String, String> params) {
    if (params['state'] != state) {
      throw const OAuthException('state_mismatch');
    }
    if (params['error'] case final error?) {
      throw OAuthException(error, params['error_description']);
    }
    return params['code'] ?? (throw const OAuthException('no_code'));
  }

  Future<OAuthTokens> exchange(
    String code,
    http.Client? httpClient,
    DateTime Function()? now,
  ) => _tokenRequest(client, httpClient, now, {
    'grant_type': 'authorization_code',
    'code': code,
    'code_verifier': verifier,
    'redirect_uri': redirectUri.toString(),
  });
}

Future<OAuthTokens> refreshOAuthTokens(
  OAuthClient client,
  String refreshToken, {
  http.Client? httpClient,
  DateTime Function()? now,
}) => _tokenRequest(client, httpClient, now, {
  'grant_type': 'refresh_token',
  'refresh_token': refreshToken,
}, previousRefreshToken: refreshToken);

/// Revokes [token] and the grant it belongs to at [client]'s revocation
/// endpoint. A token the provider no longer knows is already revoked.
Future<void> revokeOAuthToken(
  OAuthClient client,
  String token, {
  http.Client? httpClient,
}) async {
  final transport = httpClient ?? http.Client();
  try {
    final response = await transport.post(
      client.revocationEndpoint!,
      body: {'token': token},
    );
    if (response.statusCode == 200) return;
    final error = switch (_jsonOrNull(response.body)) {
      {'error': final String error} => error,
      _ => 'transport${response.statusCode}',
    };
    if (error != 'invalid_token') throw OAuthException(error);
  } finally {
    if (httpClient == null) transport.close();
  }
}

Object? _jsonOrNull(String body) {
  try {
    return jsonDecode(body);
  } on FormatException {
    return null;
  }
}

/// The query of the first request to reach [server] that carries a code or
/// an error; anything else, such as a favicon request, gets a 404.
Future<Map<String, String>> _awaitCallback(
  HttpServer server,
  String? doneHtml,
) async {
  await for (final request in server) {
    final params = request.uri.queryParameters;
    if (!params.containsKey('code') && !params.containsKey('error')) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      continue;
    }
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.html
      ..write(
        doneHtml ??
            '<!doctype html><title>Signed in</title>'
                '<p>You can close this tab.</p>',
      );
    await request.response.close();
    return params;
  }
  throw const OAuthException('no_callback');
}

Future<OAuthTokens> _tokenRequest(
  OAuthClient client,
  http.Client? httpClient,
  DateTime Function()? now,
  Map<String, String> grant, {
  String? previousRefreshToken,
}) async {
  final transport = httpClient ?? http.Client();
  try {
    final response = await transport.post(
      client.tokenEndpoint,
      body: {
        ...grant,
        'client_id': client.clientId,
        'client_secret': ?client.clientSecret,
      },
    );
    final body = jsonDecode(response.body) as Map<String, Object?>;
    if (response.statusCode != 200) {
      throw OAuthException(
        body['error'] as String? ?? 'transport${response.statusCode}',
        body['error_description'] as String?,
      );
    }
    final refresh =
        body['refresh_token'] as String? ??
        previousRefreshToken ??
        (throw const OAuthException('no_refresh_token'));
    final issued = (now ?? DateTime.now)().toUtc();
    return OAuthTokens(
      accessToken: body['access_token']! as String,
      refreshToken: refresh,
      expiresAt: issued.add(
        Duration(seconds: (body['expires_in'] as num).toInt()),
      ),
    );
  } finally {
    if (httpClient == null) transport.close();
  }
}

/// Hands out a valid access token for one account, refreshing it when it
/// expires; concurrent callers share one refresh. [onRefresh] persists the
/// new tokens.
class OAuthSession {
  OAuthSession(
    this.client,
    this._tokens, {
    required this.onRefresh,
    DateTime Function()? now,
    http.Client? httpClient,
  }) : _now = now ?? DateTime.now,
       _httpClient = httpClient;

  final OAuthClient client;
  final Future<void> Function(OAuthTokens tokens) onRefresh;
  final DateTime Function() _now;
  final http.Client? _httpClient;
  OAuthTokens _tokens;
  Future<OAuthTokens>? _refreshing;

  Future<String> accessToken() async {
    if (!_tokens.isExpired(_now().toUtc())) return _tokens.accessToken;
    _refreshing ??= _refresh();
    try {
      return (await _refreshing!).accessToken;
    } finally {
      _refreshing = null;
    }
  }

  Future<OAuthTokens> _refresh() async {
    final fresh = await refreshOAuthTokens(
      client,
      _tokens.refreshToken,
      httpClient: _httpClient,
      now: _now,
    );
    _tokens = fresh;
    await onRefresh(fresh);
    return fresh;
  }
}
