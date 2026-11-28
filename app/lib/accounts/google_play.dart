// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/services.dart';
import 'package:unitempo_core/unitempo_core.dart';

/// Google's authorization through Play services on Android, which holds the
/// grant and hands out access tokens for the calendar scopes.
abstract interface class GooglePlayAuthorization {
  Future<bool> available();

  /// An access token for [email], or for the account the user picks when
  /// [email] is null. Null when there is no grant and [prompt] is false;
  /// throws `OAuthException('cancelled')` when the user backs out.
  Future<String?> authorize({String? email, required bool prompt});

  /// Drops a token Google refused, so the next [authorize] fetches another.
  Future<void> clearToken(String token);

  Future<void> revoke(String email);
}

class ChannelGooglePlayAuthorization implements GooglePlayAuthorization {
  static const _channel = MethodChannel('com.excelano.unitempo/google');

  @override
  Future<bool> available() async =>
      await _channel.invokeMethod<bool>('available') ?? false;

  @override
  Future<String?> authorize({String? email, required bool prompt}) async {
    try {
      return await _channel.invokeMethod<String>('authorize', {
        'email': email,
        'prompt': prompt,
        'scopes': GoogleCalendarProvider.scopes,
      });
    } on PlatformException catch (e) {
      throw OAuthException(e.code, e.message);
    }
  }

  @override
  Future<void> clearToken(String token) =>
      _channel.invokeMethod<void>('clearToken', {'token': token});

  @override
  Future<void> revoke(String email) => _channel.invokeMethod<void>('revoke', {
    'email': email,
    'scopes': GoogleCalendarProvider.scopes,
  });
}
