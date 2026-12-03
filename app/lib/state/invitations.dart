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

/// A message in a mail account's inbox that carries an invitation, update
/// or cancellation, with its Message-ID header when it has one.
typedef InboxMessage = ({
  String account,
  int uidValidity,
  int uid,
  String? messageId,
});

/// The invitations that reached the user by mail and are held until
/// answered (SPEC §7.4), and the routing of each file or inbox message:
/// to the held invitation, to its copy in a calendar, or into the held
/// list. Those opened from a file are kept on the device; those from an
/// inbox are read from it again, and their messages are marked through
/// [onHandled] once nothing is left to answer.
class Invitations extends ChangeNotifier {
  Invitations({required this.store, required this.kept});

  final CalendarStore store;
  final PendingStore kept;
  var _pending = <ReceivedInvitation>[];

  /// The UIDs of held invitations opened from a file.
  final _fromFile = <String>{};

  /// The inbox messages each held invitation came from, by UID.
  final _messages = <String, Set<InboxMessage>>{};

  /// Marks messages whose invitation needs nothing more from the user.
  void Function(List<InboxMessage> messages)? onHandled;

  List<ReceivedInvitation> get pending => _pending;

  Future<void> load() async {
    _pending = [for (final file in await kept.read()) ?_parse(file)];
    _fromFile.addAll([for (final p in _pending) p.uid]);
    _show();
  }

  /// Routes [file], opened by the user or found in an inbox [from] that
  /// message. Throws a [FormatException] when it is no invitation.
  Future<ReceiveOutcome> receive(String file, {InboxMessage? from}) async {
    final invitation = ReceivedInvitation.parse(file);
    if (invitation.method == InvitationMethod.publish) {
      throw const FormatException('an event file is no invitation');
    }
    final rid = invitation.recurrenceId;
    final cancel = invitation.method == InvitationMethod.cancel;
    ReceiveOutcome outcome(Received kind, [CalendarEvent? event]) {
      if (from != null &&
          kind != Received.pending &&
          kind != Received.updatedPending) {
        onHandled?.call([from]);
      }
      return (kind: kind, invitation: invitation, event: event);
    }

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
    final held = byUid(invitation.uid);
    if (held != null &&
        rid != null &&
        held.repeats &&
        held.recurrenceId == null) {
      if (from != null) (_messages[held.uid] ??= {}).add(from);
      if (from == null) _fromFile.add(held.uid);
      await _hold([
        for (final p in _pending)
          p == held ? held.withOccurrence(invitation) : p,
      ]);
      return outcome(Received.updatedPending);
    }
    if (cancel) {
      if (held != null) {
        onHandled?.call([...?_messages[held.uid]]);
        await _release(held);
        return outcome(Received.droppedPending);
      }
      return outcome(
        invitation.invitedAddress(store.invitationAddresses) == null
            ? Received.nothingToCancel
            : Received.removedByCalendar,
      );
    }
    if (from != null) (_messages[invitation.uid] ??= {}).add(from);
    if (from == null) _fromFile.add(invitation.uid);
    if (held != null && invitation.sequence <= held.sequence) {
      await _hold(_pending);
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
    await store.mailAnswer(
      message,
      sender.account,
      sender.password,
      keep: () async {
        if (response != Response.declined) {
          await store.saveCopy(calendarId, invitation, response, attendee);
        }
      },
    );
    await dismiss(invitation);
  }

  Future<void> dismiss(ReceivedInvitation invitation) async {
    onHandled?.call([...?_messages[invitation.uid]]);
    await _release(invitation);
  }

  /// Forgets the messages of [account]'s inbox that are no longer unhandled
  /// there, the ones another device answered among them, and the held
  /// invitations left with no message and no file.
  void keepOnly(String account, int uidValidity, Set<int> unhandled) {
    for (final messages in _messages.values) {
      messages.removeWhere(
        (m) =>
            m.account == account &&
            (m.uidValidity != uidValidity || !unhandled.contains(m.uid)),
      );
    }
    final gone = [
      for (final p in _pending)
        if (!_fromFile.contains(p.uid) && (_messages[p.uid]?.isEmpty ?? true))
          p,
    ];
    if (gone.isEmpty) return;
    for (final p in gone) {
      _messages.remove(p.uid);
    }
    _pending = [
      for (final p in _pending)
        if (!gone.contains(p)) p,
    ];
    _show();
  }

  /// The Message-ID of the newest message received for the event [uid] that
  /// has one.
  String? messageIdOf(String uid) =>
      [for (final m in _messages[uid] ?? const <InboxMessage>{}) ?m.messageId]
          .lastOrNull;

  ReceivedInvitation? byUid(String uid) =>
      _pending.where((p) => p.uid == uid).firstOrNull;

  Future<void> _release(ReceivedInvitation invitation) {
    _messages.remove(invitation.uid);
    _fromFile.remove(invitation.uid);
    return _hold([
      for (final p in _pending)
        if (p != invitation) p,
    ]);
  }

  Future<void> _hold(List<ReceivedInvitation> pending) async {
    _pending = pending;
    await kept.write([
      for (final p in pending)
        if (_fromFile.contains(p.uid)) p.encode(),
    ]);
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
  notes: readDescription(invitation.description).notes,
);

ReceivedInvitation? _parse(String file) {
  try {
    return ReceivedInvitation.parse(file);
  } on FormatException {
    return null;
  }
}
