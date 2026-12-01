// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';
import '../state/invitations.dart';
import 'event_detail_page.dart';
import 'event_file_page.dart';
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
  try {
    final events = ReceivedInvitation.eventsOf(contents);
    unawaited(
      navigator.push(
        MaterialPageRoute(builder: (_) => EventFilePage(events: events)),
      ),
    );
    return;
  } on FormatException {
    // Not an event file.
  } on Object catch (e) {
    say(l.actionFailed('$e'));
    return;
  }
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
        Received.cancelledCopy ||
        Received.inCalendar:
      if (outcome.kind == Received.updatedCopy) say(l.copyUpdated);
      unawaited(
        navigator.push(
          MaterialPageRoute(
            builder: (_) => EventDetailPage(event: outcome.event!),
          ),
        ),
      );
    case Received.removedByCalendar:
      say(l.removedByCalendar);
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
        uniformTypeIdentifiers: ['com.apple.ical.ics'],
      ),
    ],
  );
  if (file != null) await openInvitationFile(await file.readAsString());
}

const _files = MethodChannel('com.excelano.unitempo/files');

/// Opens the invitation files other apps opened with Unitempo: those
/// waiting from before it started, then each one as it arrives. Each is
/// `{"path": ...}`, or `{"content": ...}` where the platform hands over the
/// file's text rather than a path.
Future<void> listenForInvitationFiles() async {
  _files.setMethodCallHandler((call) async {
    if (call.method == 'open') await _openAll(call.arguments as List);
  });
  try {
    await _openAll(await _files.invokeListMethod<Object?>('take') ?? const []);
  } on MissingPluginException {
    // This platform hands over no files.
  }
}

Future<void> _openAll(List<Object?> items) async {
  for (final item in items.cast<Map<Object?, Object?>>()) {
    final String contents;
    try {
      contents =
          item['content'] as String? ??
          await File(item['path']! as String).readAsString();
    } on Object catch (e) {
      final context = navigatorKey.currentContext;
      if (context != null && context.mounted) {
        messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text(context.l10n.actionFailed('$e'))),
        );
      }
      continue;
    }
    await openInvitationFile(contents);
  }
}
