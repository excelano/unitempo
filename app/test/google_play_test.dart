// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/accounts/google_play.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.excelano.unitempo/google');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final play = ChannelGooglePlayAuthorization();

  setUp(() {
    messenger.setMockMethodCallHandler(
      channel,
      (_) => throw PlatformException(code: 'failed', message: 'no service'),
    );
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('Play services that cannot be asked are not available', () async {
    expect(await play.available(), isFalse);
  });

  test('a failed token clearing or revocation is an OAuthException', () async {
    final failed = throwsA(
      isA<OAuthException>().having((e) => e.code, 'code', 'failed'),
    );
    await expectLater(play.clearToken('t'), failed);
    await expectLater(play.revoke('a@gmail.com'), failed);
  });
}
