// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  group('session', sessionTests);
  test('RFC 7636 appendix B challenge', () {
    expect(
      pkceChallenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );
  });

  test(
    'generated verifiers are 43 to 128 unreserved characters and differ',
    () {
      final a = generatePkceVerifier(), b = generatePkceVerifier();
      expect(a, matches(RegExp(r'^[A-Za-z0-9\-._~]{43,128}$')));
      expect(a, isNot(b));
    },
  );

  final client = OAuthClient(
    authorizationEndpoint: Uri.parse('https://auth.example/authorize'),
    tokenEndpoint: Uri.parse('https://auth.example/token'),
    clientId: 'client-1',
    clientSecret: 'secret-1',
    scopes: ['scope.a', 'scope.b'],
    extraAuthorizationParameters: {'access_type': 'offline'},
  );
  final now = DateTime.utc(2026, 11, 22, 12);

  MockClient tokenEndpoint(void Function(Map<String, String> form) check) =>
      MockClient((request) async {
        expect(request.url, client.tokenEndpoint);
        check(Uri.splitQueryString(request.body));
        return http.Response(
          jsonEncode({
            'access_token': 'access-1',
            'refresh_token': 'refresh-1',
            'expires_in': 3600,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

  test('loopback sign-in: PKCE, state, code exchange', () async {
    late Uri authorization;
    final tokens = await signInWithLoopback(
      client,
      now: () => now,
      openBrowser: (url) async {
        authorization = url;
        final q = url.queryParameters;
        final redirect = Uri.parse(
          q['redirect_uri']!,
        ).replace(queryParameters: {'code': 'code-1', 'state': q['state']!});
        final response = await HttpClient()
            .getUrl(redirect)
            .then((r) => r.close());
        expect(response.statusCode, 200);
        await response.drain<void>();
      },
      httpClient: tokenEndpoint((form) {
        expect(form['grant_type'], 'authorization_code');
        expect(form['code'], 'code-1');
        expect(form['client_id'], 'client-1');
        expect(form['client_secret'], 'secret-1');
        expect(
          pkceChallenge(form['code_verifier']!),
          authorization.queryParameters['code_challenge'],
        );
        expect(
          form['redirect_uri'],
          authorization.queryParameters['redirect_uri'],
        );
      }),
    );

    final q = authorization.queryParameters;
    expect(q['response_type'], 'code');
    expect(q['scope'], 'scope.a scope.b');
    expect(q['code_challenge_method'], 'S256');
    expect(q['access_type'], 'offline');
    expect(Uri.parse(q['redirect_uri']!).host, '127.0.0.1');
    expect(tokens.accessToken, 'access-1');
    expect(tokens.refreshToken, 'refresh-1');
    expect(tokens.expiresAt, now.add(const Duration(hours: 1)));
  });

  test('a client may ask for the redirect on localhost', () async {
    final local = OAuthClient(
      authorizationEndpoint: client.authorizationEndpoint,
      tokenEndpoint: client.tokenEndpoint,
      clientId: 'client-1',
      scopes: ['scope.a'],
      loopbackHost: 'localhost',
    );
    late Uri redirect;
    await signInWithLoopback(
      local,
      now: () => now,
      openBrowser: (url) async {
        final q = url.queryParameters;
        redirect = Uri.parse(q['redirect_uri']!);
        final response = await HttpClient()
            .getUrl(
              redirect.replace(
                queryParameters: {'code': 'code-1', 'state': q['state']!},
              ),
            )
            .then((r) => r.close());
        await response.drain<void>();
      },
      httpClient: tokenEndpoint((form) {
        expect(form.containsKey('client_secret'), isFalse);
        expect(form['redirect_uri'], redirect.toString());
      }),
    );
    expect(redirect.host, 'localhost');
    expect(redirect.port, isNot(0));
  });

  test('the code is exchanged only after beforeExchange completes', () async {
    final events = <String>[];
    final ready = Completer<void>();
    final signIn = signInWithLoopback(
      client,
      now: () => now,
      beforeExchange: () {
        events.add('waiting');
        return ready.future;
      },
      openBrowser: (url) async {
        final q = url.queryParameters;
        final response = await HttpClient()
            .getUrl(
              Uri.parse(q['redirect_uri']!).replace(
                queryParameters: {'code': 'code-1', 'state': q['state']!},
              ),
            )
            .then((r) => r.close());
        await response.drain<void>();
        events.add('page shown');
      },
      httpClient: tokenEndpoint((_) => events.add('exchange')),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(events, unorderedEquals(['waiting', 'page shown']));
    ready.complete();
    await signIn;
    expect(events.last, 'exchange');
  });

  test('a callback with the wrong state is refused', () async {
    await expectLater(
      signInWithLoopback(
        client,
        openBrowser: (url) async {
          final redirect = Uri.parse(
            url.queryParameters['redirect_uri']!,
          ).replace(queryParameters: {'code': 'c', 'state': 'forged'});
          await HttpClient().getUrl(redirect).then((r) => r.close());
        },
        httpClient: tokenEndpoint((_) => fail('no exchange expected')),
      ),
      throwsA(isA<OAuthException>()),
    );
  });

  test('a denied consent is reported', () async {
    await expectLater(
      signInWithLoopback(
        client,
        openBrowser: (url) async {
          final q = url.queryParameters;
          final redirect = Uri.parse(q['redirect_uri']!).replace(
            queryParameters: {'error': 'access_denied', 'state': q['state']!},
          );
          await HttpClient().getUrl(redirect).then((r) => r.close());
        },
        httpClient: tokenEndpoint((_) => fail('no exchange expected')),
      ),
      throwsA(
        isA<OAuthException>().having((e) => e.code, 'code', 'access_denied'),
      ),
    );
  });

  test('a sign-in can be cancelled while it waits for the browser', () async {
    final cancel = Completer<void>();
    final signIn = signInWithLoopback(
      client,
      openBrowser: (_) async => cancel.complete(),
      cancel: cancel.future,
      httpClient: tokenEndpoint((_) => fail('no exchange expected')),
    );
    await expectLater(
      signIn,
      throwsA(isA<OAuthException>().having((e) => e.code, 'code', 'cancelled')),
    );
  });

  group('redirect sign-in', () {
    final public = OAuthClient(
      authorizationEndpoint: client.authorizationEndpoint,
      tokenEndpoint: client.tokenEndpoint,
      clientId: 'client-1',
      scopes: ['scope.a'],
    );
    final redirectUri = Uri.parse('com.example.app:/oauth2redirect');

    test('PKCE, state and the code exchange, with no secret', () async {
      late Uri authorization;
      final tokens = await signInWithRedirect(
        public,
        redirectUri: redirectUri,
        now: () => now,
        authenticate: (url) async {
          authorization = url;
          return redirectUri.replace(
            queryParameters: {
              'code': 'code-1',
              'state': url.queryParameters['state']!,
            },
          );
        },
        httpClient: tokenEndpoint((form) {
          expect(form['grant_type'], 'authorization_code');
          expect(form['code'], 'code-1');
          expect(form['redirect_uri'], redirectUri.toString());
          expect(form.containsKey('client_secret'), isFalse);
          expect(
            pkceChallenge(form['code_verifier']!),
            authorization.queryParameters['code_challenge'],
          );
        }),
      );

      final q = authorization.queryParameters;
      expect(q['redirect_uri'], redirectUri.toString());
      expect(q['code_challenge_method'], 'S256');
      expect(q['response_type'], 'code');
      expect(tokens.refreshToken, 'refresh-1');
      expect(tokens.expiresAt, now.add(const Duration(hours: 1)));
    });

    test('a callback with the wrong state is refused', () async {
      await expectLater(
        signInWithRedirect(
          public,
          redirectUri: redirectUri,
          authenticate: (url) async => redirectUri.replace(
            queryParameters: {'code': 'c', 'state': 'forged'},
          ),
          httpClient: tokenEndpoint((_) => fail('no exchange expected')),
        ),
        throwsA(
          isA<OAuthException>().having((e) => e.code, 'code', 'state_mismatch'),
        ),
      );
    });

    test('a denied consent is reported', () async {
      await expectLater(
        signInWithRedirect(
          public,
          redirectUri: redirectUri,
          authenticate: (url) async => redirectUri.replace(
            queryParameters: {
              'error': 'access_denied',
              'state': url.queryParameters['state']!,
            },
          ),
          httpClient: tokenEndpoint((_) => fail('no exchange expected')),
        ),
        throwsA(
          isA<OAuthException>().having((e) => e.code, 'code', 'access_denied'),
        ),
      );
    });
  });

  test('refresh keeps the old refresh token when none is returned', () async {
    final tokens = await refreshOAuthTokens(
      client,
      'refresh-1',
      now: () => now,
      httpClient: MockClient((request) async {
        final form = Uri.splitQueryString(request.body);
        expect(form['grant_type'], 'refresh_token');
        expect(form['refresh_token'], 'refresh-1');
        return http.Response(
          jsonEncode({'access_token': 'access-2', 'expires_in': 3599}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    expect(tokens.accessToken, 'access-2');
    expect(tokens.refreshToken, 'refresh-1');
  });

  test('tokens round-trip through JSON and know when they expire', () {
    final tokens = OAuthTokens(
      accessToken: 'a',
      refreshToken: 'r',
      expiresAt: now,
    );
    final back = OAuthTokens.fromJson(tokens.toJson());
    expect(
      (back.accessToken, back.refreshToken, back.expiresAt),
      ('a', 'r', now),
    );
    expect(back.isExpired(now.subtract(const Duration(minutes: 2))), isTrue);
    expect(back.isExpired(now.subtract(const Duration(minutes: 10))), isFalse);
  });

  group('revocation', () {
    final revocable = OAuthClient(
      authorizationEndpoint: client.authorizationEndpoint,
      tokenEndpoint: client.tokenEndpoint,
      revocationEndpoint: Uri.parse('https://auth.example/revoke'),
      clientId: 'client-1',
      scopes: const ['s'],
    );

    test('posts the token to the revocation endpoint', () async {
      late http.Request sent;
      await revokeOAuthToken(
        revocable.revocationEndpoint!,
        'refresh-1',
        httpClient: MockClient((request) async {
          sent = request;
          return http.Response('{}', 200);
        }),
      );
      expect(sent.method, 'POST');
      expect(sent.url, revocable.revocationEndpoint);
      expect(Uri.splitQueryString(sent.body), {'token': 'refresh-1'});
    });

    test('a token the provider no longer knows counts as revoked', () async {
      await revokeOAuthToken(
        revocable.revocationEndpoint!,
        'refresh-1',
        httpClient: MockClient(
          (_) async => http.Response('{"error":"invalid_token"}', 400),
        ),
      );
    });

    test('a refusal for any other reason throws', () async {
      await expectLater(
        revokeOAuthToken(
          revocable.revocationEndpoint!,
          'refresh-1',
          httpClient: MockClient((_) async => http.Response('', 503)),
        ),
        throwsA(
          isA<OAuthException>().having((e) => e.code, 'code', 'transport503'),
        ),
      );
    });

    test('on iOS each provider redirects to a scheme the app watches', () {
      const id = '123-abc.apps.googleusercontent.com';
      expect(
        GoogleCalendarProvider.oauthClient(clientId: id, ios: true).redirectUri,
        Uri.parse('com.googleusercontent.apps.123-abc:/oauth2redirect'),
      );
      expect(
        MicrosoftCalendarProvider.oauthClient(
          clientId: 'id',
          ios: true,
        ).redirectUri,
        Uri.parse('msauth.com.excelano.unitempo://auth'),
      );
      expect(
        GoogleCalendarProvider.oauthClient(
          clientId: id,
          clientSecret: 's',
        ).redirectUri,
        isNull,
      );
    });

    test('Google can revoke and Microsoft has nowhere to', () {
      expect(
        GoogleCalendarProvider.oauthClient(
          clientId: 'id',
          clientSecret: 's',
        ).revocationEndpoint,
        Uri.parse('https://oauth2.googleapis.com/revoke'),
      );
      expect(
        MicrosoftCalendarProvider.oauthClient(
          clientId: 'id',
        ).revocationEndpoint,
        isNull,
      );
    });
  });
}

void sessionTests() {
  final client = OAuthClient(
    authorizationEndpoint: Uri.parse('https://auth.example/authorize'),
    tokenEndpoint: Uri.parse('https://auth.example/token'),
    clientId: 'client-1',
    scopes: const ['s'],
  );
  var now = DateTime.utc(2026, 11, 22, 12);

  test(
    'a session refreshes once when the token expires and saves it',
    () async {
      var refreshes = 0;
      final saved = <OAuthTokens>[];
      final session = OAuthSession(
        client,
        OAuthTokens(
          accessToken: 'a1',
          refreshToken: 'r1',
          expiresAt: now.add(const Duration(hours: 1)),
        ),
        onRefresh: (t) async => saved.add(t),
        now: () => now,
        httpClient: MockClient((request) async {
          refreshes++;
          return http.Response(
            jsonEncode({'access_token': 'a2', 'expires_in': 3600}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      expect(await session.accessToken(), 'a1');
      now = now.add(const Duration(hours: 1));
      final both = await Future.wait([
        session.accessToken(),
        session.accessToken(),
      ]);
      expect(both, ['a2', 'a2']);
      expect(refreshes, 1);
      expect(saved.single.refreshToken, 'r1');
    },
  );
}
