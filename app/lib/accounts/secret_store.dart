// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where account tokens are kept: the platform's secret store in the app,
/// memory in tests.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// The platform's secret store. Values are kept base64url-encoded: on
/// Linux, a value containing a double quote was lost on write
/// (flutter_secure_storage_linux 3.0.3, measured 2026-11-22), while plain
/// alphanumeric values of 500 characters were kept.
class PlatformSecretStore implements SecretStore {
  const PlatformSecretStore();

  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) async {
    final stored = await _storage.read(key: key);
    return stored == null ? null : utf8.decode(base64Url.decode(stored));
  }

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: base64Url.encode(utf8.encode(value)));

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class MemorySecretStore implements SecretStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}
