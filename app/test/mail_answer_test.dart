// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/ui/mail_answer.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'invitations_test.dart' show invitation;

void main() {
  String answer({String? inReplyTo}) {
    final held = ReceivedInvitation.parse(invitation());
    return answerMessage(
      (
        invitedAddress: 'me@example.org',
        attendees: const [],
        inReplyTo: inReplyTo,
        organizer: 'troop@gmail.example',
        invitation: held.mailInvitation,
      ),
      'me@example.org',
      Response.accepted,
      from: 'me@example.org',
      now: DateTime.utc(2026, 11, 23),
      locale: TimeLocale.en,
    ).encode();
  }

  test('an answer to an invitation from the inbox is threaded to it', () {
    final text = answer(inReplyTo: '<inv@host>');
    expect(text, contains('In-Reply-To: <inv@host>\r\n'));
    expect(text, contains('References: <inv@host>\r\n'));
  });

  test('an answer to an invitation with no message is not threaded', () {
    final text = answer();
    expect(text, isNot(contains('In-Reply-To')));
    expect(text, isNot(contains('References')));
  });

  test('attendees to answer as are listed once, ignoring case', () {
    expect(
      answerAttendees(['a@x.org', 'B@x.org', 'A@X.org', 'b@x.org', 'c@x.org']),
      ['a@x.org', 'B@x.org', 'c@x.org'],
    );
  });
}
