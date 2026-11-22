// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

final class Calendar {
  const Calendar({
    required this.id,
    required this.accountId,
    required this.name,
    required this.writable,
  });

  final String id, accountId, name;
  final bool writable;
}
