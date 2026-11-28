// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

final class Calendar {
  const Calendar({
    required this.id,
    required this.accountId,
    required this.name,
    required this.writable,
    this.canInvite = true,
    bool? canInviteToSeries,
    this.color,
  }) : canInviteToSeries = canInviteToSeries ?? canInvite;

  final String id, accountId, name;
  final bool writable;

  /// False on a calendar whose server sends no invitations, which takes
  /// events without attendees only.
  final bool canInvite;

  /// False on a calendar whose server sends a series to its attendees as a
  /// single meeting, as cPanel's does, which takes a series without
  /// attendees only.
  final bool canInviteToSeries;

  /// The colour the service gives the calendar, as an opaque 0xAARRGGBB, or
  /// null where it gives none.
  final int? color;
}
