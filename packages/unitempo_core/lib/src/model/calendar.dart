// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

final class Calendar {
  const Calendar({
    required this.id,
    required this.accountId,
    required this.name,
    required this.writable,
    this.canInvite = true,
  });

  final String id, accountId, name;
  final bool writable;

  /// False on a calendar whose server sends no invitations, which takes
  /// events without attendees only.
  final bool canInvite;
}
