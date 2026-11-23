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

  /// Already in a Google or Microsoft calendar, which applied it.
  inCalendar,

  /// A cancellation a Google or Microsoft calendar applied by removing the
  /// event.
  removedByCalendar,
}

typedef ReceiveOutcome = ({
  Received kind,
  ReceivedInvitation invitation,

  /// What to open: the copy or the calendar's event, or the occurrence the
  /// file names.
  CalendarEvent? event,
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
    final rid = invitation.recurrenceId;
    ReceiveOutcome outcome(Received kind, [CalendarEvent? event]) =>
        (kind: kind, invitation: invitation, event: event);
    final cancel = invitation.method == InvitationMethod.cancel;
    if (await store.findCopy(invitation.uid) case (final keeper, final ref)?) {
      Future<CalendarEvent> copy() => keeper.copyEvent(ref.id, occurrence: rid);
      if (cancel) {
        await keeper.cancelCopy(ref.id, invitation);
        await store.reload();
        return outcome(Received.cancelledCopy, await copy());
      }
      if (invitation.sequence <= ref.sequence) {
        return outcome(Received.alreadyInCalendar, await copy());
      }
      await keeper.updateCopy(ref.id, invitation);
      await store.reload();
      return outcome(Received.updatedCopy, await copy());
    }
    if (await store.findInvitation(invitation.uid, occurrence: rid)
        case final event?) {
      return outcome(Received.inCalendar, event);
    }
    final held = _pending.where((p) => p.uid == invitation.uid).firstOrNull;
    if (cancel) {
      if (held != null) {
        await _hold([
          for (final p in _pending)
            if (p != held) p,
        ]);
        return outcome(Received.droppedPending);
      }
      return outcome(
        invitation.invitedAddress(store.invitationAddresses) == null
            ? Received.nothingToCancel
            : Received.removedByCalendar,
      );
    }
    if (held != null && invitation.sequence <= held.sequence) {
      return outcome(Received.pending);
    }
    await _hold([
      for (final p in _pending)
        if (p != held) p,
      invitation,
    ]);
    return outcome(held == null ? Received.pending : Received.updatedPending);
  }

  /// Sends [message], the answer, from [sender], then for Accept or Maybe
  /// saves the copy to [calendarId] with the answer on [attendee].
  Future<void> answer(
    ReceivedInvitation invitation,
    Response response, {
    required MailMessage message,
    required MailSender sender,
    required String attendee,
    required String calendarId,
  }) async {
    await store.sendMail(message, sender.account, sender.password);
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
