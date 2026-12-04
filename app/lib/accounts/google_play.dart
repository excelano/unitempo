// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/services.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// An access token, and the device's name for the account it is for when
/// Play services gives one.
typedef GoogleGrant = ({String token, String? account});

/// Google's authorization through Play services on Android, which holds the
/// grant and hands out access tokens for the calendar scopes.
abstract interface class GooglePlayAuthorization {
  Future<bool> available();

  /// A grant for [email], or for the account the user picks when [email] is
  /// null. Null when there is no grant and [prompt] is false; throws
  /// `OAuthException('cancelled')` when the user backs out.
  Future<GoogleGrant?> authorize({String? email, required bool prompt});

  /// Drops a token Google refused, so the next [authorize] fetches another.
  Future<void> clearToken(String token);

  Future<void> revoke(String email);

  Future<void> listenForLateGrants(
    Future<void> Function(GoogleGrant grant) onGrant,
  );
}

class ChannelGooglePlayAuthorization implements GooglePlayAuthorization {
  static const _channel = MethodChannel('com.excelano.unitempo/google');

  @override
  Future<bool> available() async {
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<GoogleGrant?> authorize({String? email, required bool prompt}) async {
    try {
      final grant = await _channel.invokeMapMethod<String, String>(
        'authorize',
        {
          'email': email,
          'prompt': prompt,
          'scopes': GoogleCalendarProvider.scopes,
        },
      );
      return grant == null ? null : _grant(grant);
    } on PlatformException catch (e) {
      throw OAuthException(e.code, e.message);
    }
  }

  @override
  Future<void> clearToken(String token) =>
      _call('clearToken', {'token': token});

  @override
  Future<void> revoke(String email) => _call('revoke', {
    'email': email,
    'scopes': GoogleCalendarProvider.scopes,
  });

  @override
  Future<void> listenForLateGrants(
    Future<void> Function(GoogleGrant grant) onGrant,
  ) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'grant') await onGrant(_grant(call.arguments));
    });
    final waiting = await _channel.invokeMethod<Object?>('takeGrant');
    if (waiting != null) await onGrant(_grant(waiting));
  }

  GoogleGrant _grant(Object? map) {
    final grant = (map! as Map).cast<String, String?>();
    return (token: grant['token']!, account: grant['account']);
  }

  Future<void> _call(String method, Map<String, Object?> arguments) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on PlatformException catch (e) {
      throw OAuthException(e.code, e.message);
    }
  }
}
