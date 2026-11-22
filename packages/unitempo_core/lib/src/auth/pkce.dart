// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// A fresh RFC 7636 code verifier: 64 random unreserved characters.
String generatePkceVerifier() => randomUrlSafe(48);

/// The S256 challenge for [verifier].
String pkceChallenge(String verifier) =>
    _unpadded(sha256.convert(ascii.encode(verifier)).bytes);

/// Random bytes as unpadded base64url, for verifiers and `state`.
String randomUrlSafe(int bytes) {
  final random = Random.secure();
  return _unpadded([for (var i = 0; i < bytes; i++) random.nextInt(256)]);
}

String _unpadded(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');
