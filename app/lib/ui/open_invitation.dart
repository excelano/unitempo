// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../state/invitations.dart';
import 'event_detail_page.dart';
import 'invitation_page.dart';

/// Takes in an invitation file another app handed over, or the user
/// picked, and opens where it went: the held invitation, or its copy in a
/// calendar. It returns once that screen is open.
Future<void> openInvitationFile(String contents) async {
  final context = navigatorKey.currentContext;
  if (context == null) return;
  final l = context.l10n;
  final invitations = AppScope.of(context).invitations;
  final navigator = navigatorKey.currentState!;
  final messenger = messengerKey.currentState;
  void say(String text) =>
      messenger?.showSnackBar(SnackBar(content: Text(text)));
  final ReceiveOutcome outcome;
  try {
    outcome = await invitations.receive(contents);
  } on FormatException {
    say(l.notAnInvitation);
    return;
  } on Object catch (e) {
    say(l.actionFailed('$e'));
    return;
  }
  switch (outcome.kind) {
    case Received.pending || Received.updatedPending:
      if (outcome.kind == Received.updatedPending) say(l.invitationUpdated);
      unawaited(
        navigator.push(
          MaterialPageRoute(
            builder: (_) => InvitationPage(uid: outcome.invitation.uid),
          ),
        ),
      );
    case Received.updatedCopy ||
        Received.alreadyInCalendar ||
        Received.cancelledCopy:
      if (outcome.kind == Received.updatedCopy) say(l.copyUpdated);
      final copy = await outcome.keeper!.getEvent(outcome.copyId!);
      unawaited(
        navigator.push(
          MaterialPageRoute(builder: (_) => EventDetailPage(event: copy)),
        ),
      );
    case Received.droppedPending:
      say(l.invitationCancelled);
    case Received.nothingToCancel:
      say(l.unknownCancellation);
  }
}

/// Lets the user pick an invitation file and opens it.
Future<void> pickInvitationFile() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'iCalendar',
        extensions: ['ics'],
        mimeTypes: ['text/calendar'],
      ),
    ],
  );
  if (file != null) await openInvitationFile(await file.readAsString());
}
