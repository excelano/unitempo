// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/services.dart';
import 'package:unitempo_core/unitempo_core.dart';

const _channel = MethodChannel('com.excelano.unitempo/sign-in-sheet');

/// Shows [url] in Apple's web authentication session, a sheet over the app
/// that keeps no cookies, and returns the URL the provider sent back to
/// [redirect]'s scheme. Closing the sheet throws `OAuthException('cancelled')`.
Future<Uri> authenticateInSheet(Uri url, Uri redirect) async {
  try {
    final callback = await _channel.invokeMethod<String>('authenticate', {
      'url': url.toString(),
      'callbackScheme': redirect.scheme,
    });
    return Uri.parse(callback!);
  } on PlatformException catch (e) {
    throw OAuthException(e.code, e.message);
  }
}
