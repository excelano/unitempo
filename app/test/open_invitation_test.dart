// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:file_selector_ios/file_selector_ios.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/ui/open_invitation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the invitation picker opens on iPhone and iPad', () async {
    const channel =
        'dev.flutter.pigeon.file_selector_ios.FileSelectorApi.openFile';
    var asked = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(channel, (_) async {
          asked = true;
          return const StandardMessageCodec().encodeMessage([<String>[]]);
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler(channel, null),
    );
    FileSelectorPlatform.instance = FileSelectorIOS();

    await pickInvitationFile();

    expect(asked, isTrue);
  });
}
