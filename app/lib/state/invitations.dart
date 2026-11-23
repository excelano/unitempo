// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../accounts/accounts.dart';
import 'calendar_store.dart';

/// Where pending invitations are kept between runs, as their files.
abstract interface class PendingStore {
  Future<List<String>> read();
  Future<void> write(List<String> files);
}

/// A JSON list of the files in the app's support folder.
class FilePendingStore implements PendingStore {
  Future<File> get _file async => File(
    '${(await getApplicationSupportDirectory()).path}/pending_invitations.json',
  );

  @override
  Future<List<String>> read() async {
    final file = await _file;
    if (!await file.exists()) return const [];
    return (jsonDecode(await file.readAsString()) as List).cast<String>();
  }

  @override
  Future<void> write(List<String> files) async {
    final file = await _file;
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(files));
  }
}

class MemoryPendingStore implements PendingStore {
  var files = <String>[];

  @override
  Future<List<String>> read() async => files;

  @override
  Future<void> write(List<String> files) async => this.files = files;
}

enum Received {
  /// Held, waiting for an answer.
  pending,

  /// Replaced the invitation held for the same event.
  updatedPending,

  /// Changed the copy in the calendar.
  updatedCopy,

  /// Already in the calendar, with nothing newer.
  alreadyInCalendar,

  /// Marked the copy in the calendar as cancelled.
  cancelledCopy,

  /// Dropped the invitation held for the same event.
  droppedPending,

  /// A cancellation of an event Unitempo does not know.
  nothingToCancel,
}

typedef ReceiveOutcome = ({
  Received kind,
  ReceivedInvitation invitation,
  String? copyId,
});

/// The invitations that reached the user by mail and are held until
/// answered (SPEC §7.4), and the routing of each file a mail client hands
/// over: to the held invitation, to its copy in a calendar, or into the
/// held list.
class Invitations extends ChangeNotifier {
  Invitations({required this.store, required this.kept});

  final CalendarStore store;
  final PendingStore kept;
  var _pending = <ReceivedInvitation>[];

  List<ReceivedInvitation> get pending => _pending;

  Future<void> load() async {
    _pending = [for (final file in await kept.read()) ?_parse(file)];
    _show();
  }

  /// Throws a [FormatException] when [file] is no invitation.
  Future<ReceiveOutcome> receive(String file) async {
    final invitation = ReceivedInvitation.parse(file);
    final copy = await store.findCopy(invitation.uid);
    final held = _pending.where((p) => p.uid == invitation.uid).firstOrNull;
    ReceiveOutcome outcome(Received kind) =>
        (kind: kind, invitation: invitation, copyId: copy?.$2.id);
    switch (invitation.method) {
      case InvitationMethod.request:
        if (copy case (final keeper, final ref)?) {
          if (invitation.sequence <= ref.sequence) {
            return outcome(Received.alreadyInCalendar);
          }
          await keeper.updateCopy(ref.id, invitation);
          await store.reload();
          return outcome(Received.updatedCopy);
        }
        if (held != null && invitation.sequence < held.sequence) {
          return outcome(Received.pending);
        }
        await _hold([
          for (final p in _pending)
            if (p != held) p,
          invitation,
        ]);
        return outcome(
          held == null ? Received.pending : Received.updatedPending,
        );
      case InvitationMethod.cancel:
        if (copy case (final keeper, final ref)?) {
          await keeper.cancelCopy(ref.id, invitation);
          await store.reload();
          return outcome(Received.cancelledCopy);
        }
        if (held == null) return outcome(Received.nothingToCancel);
        await _hold([
          for (final p in _pending)
            if (p != held) p,
        ]);
        return outcome(Received.droppedPending);
    }
  }

  /// Sends [response] from [sender], answering as [attendee], then for
  /// Accept or Maybe saves the copy to [calendarId].
  Future<void> answer(
    ReceivedInvitation invitation,
    Response response, {
    required MailSender sender,
    required String attendee,
    required String calendarId,
    required TimeLocale locale,
  }) async {
    await store.sendMail(
      imipReply(
        invitation.mailInvitation(attendee),
        response,
        from: sender.account.address,
        now: DateTime.now().toUtc(),
        locale: locale,
      ),
      sender.account,
      sender.password,
    );
    if (response != Response.declined) {
      await store.saveCopy(calendarId, invitation, response, attendee);
    }
    await dismiss(invitation);
  }

  Future<void> dismiss(ReceivedInvitation invitation) => _hold([
    for (final p in _pending)
      if (p != invitation) p,
  ]);

  ReceivedInvitation? byUid(String uid) =>
      _pending.where((p) => p.uid == uid).firstOrNull;

  Future<void> _hold(List<ReceivedInvitation> pending) async {
    _pending = pending;
    await kept.write([for (final p in pending) p.encode()]);
    _show();
  }

  void _show() {
    store.showPending([for (final p in _pending) pendingEvent(p)]);
    notifyListeners();
  }
}

const pendingPrefix = 'pending:';

/// [invitation] as an event on the calendar views.
CalendarEvent pendingEvent(ReceivedInvitation invitation) => CalendarEvent(
  providerId: '$pendingPrefix${invitation.uid}',
  accountId: '',
  calendarId: '',
  title: invitation.title,
  startUtc: invitation.startUtc,
  endUtc: invitation.endUtc,
  allDay: invitation.allDay,
  organizerEmail: invitation.organizer,
  userIsOrganizer: false,
  userIsInvited: true,
  pending: true,
  attendees: invitation.attendees,
  location: invitation.location,
);

ReceivedInvitation? _parse(String file) {
  try {
    return ReceivedInvitation.parse(file);
  } on FormatException {
    return null;
  }
}
