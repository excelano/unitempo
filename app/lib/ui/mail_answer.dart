// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../accounts/accounts.dart';
import '../app.dart';

/// Shows the answer to [invitation] as it will be sent by mail, with the
/// address to send it from, and sends it on confirmation; true once sent.
Future<bool> showMailAnswer(
  BuildContext context, {
  required CalendarEvent invitation,
  required Response response,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _MailAnswer(invitation: invitation, response: response),
    ) ??
    false;

class _MailAnswer extends StatefulWidget {
  const _MailAnswer({required this.invitation, required this.response});

  final CalendarEvent invitation;
  final Response response;

  @override
  State<_MailAnswer> createState() => _MailAnswerState();
}

class _MailAnswerState extends State<_MailAnswer> {
  Future<(MailInvitation, List<MailSender>)>? _loading;
  MailSender? _sender;
  var _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading != null) return;
    final scope = AppScope.of(context);
    _loading = () async {
      final (invitation, senders) = await (
        scope.store.mailInvitation(widget.invitation),
        scope.accounts.mailSenders(),
      ).wait;
      MailSender? from(String? address) => senders
          .where(
            (s) => s.account.address.toLowerCase() == address?.toLowerCase(),
          )
          .firstOrNull;
      _sender =
          from(invitation.invitedAddress) ??
          from(scope.accounts.defaultReplyAddress) ??
          senders.firstOrNull;
      return (invitation, senders);
    }();
  }

  MailMessage _message(MailInvitation invitation, MailSender sender) =>
      imipReply(
        invitation,
        widget.response,
        from: sender.account.address,
        now: AppScope.of(context).nowUtc(),
        locale: context.invitationLocale,
      );

  Future<void> _send(MailInvitation invitation) async {
    final sender = _sender!;
    final l = context.l10n;
    final store = AppScope.of(context).store;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await store.answerByMail(
        widget.invitation,
        widget.response,
        _message(invitation, sender),
        sender.account,
        sender.password,
      );
      navigator.pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is MailException && e.code == 535
            ? l.mailRefused(sender.account.address)
            : l.actionFailed('$e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return FutureBuilder(
      future: _loading,
      builder: (context, snapshot) {
        final loaded = snapshot.data;
        final sender = _sender;
        return AlertDialog(
          title: Text(l.sendYourAnswer),
          content: SizedBox(
            width: 440,
            child: switch ((loaded, snapshot.error)) {
              (_, final error?) => Text(l.actionFailed('$error')),
              (null, _) => const Center(
                heightFactor: 2,
                child: CircularProgressIndicator(),
              ),
              ((final invitation, final senders)?, _) => SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.answerTo(invitation.organizer)),
                    const SizedBox(height: 16),
                    if (sender == null)
                      Text(l.noAddressToAnswerFrom)
                    else ...[
                      DropdownButtonFormField<MailSender>(
                        initialValue: sender,
                        decoration: InputDecoration(
                          labelText: l.answerFrom,
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          for (final s in senders)
                            DropdownMenuItem(
                              value: s,
                              child: Text(s.account.address),
                            ),
                        ],
                        onChanged: _busy
                            ? null
                            : (s) => setState(() => _sender = s),
                      ),
                      const SizedBox(height: 16),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(color: theme.dividerColor),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(_message(invitation, sender).text),
                        ),
                      ),
                      if (sender.account.address.toLowerCase() !=
                          invitation.invitedAddress.toLowerCase()) ...[
                        const SizedBox(height: 12),
                        Text(
                          l.answerFromUninvited(
                            sender.account.address,
                            invitation.invitedAddress,
                          ),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                    if (_error case final error?) ...[
                      const SizedBox(height: 12),
                      Text(
                        error,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            },
          ),
          actions: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(false),
              child: Text(l.cancel),
            ),
            FilledButton(
              onPressed: loaded != null && sender != null && !_busy
                  ? () => _send(loaded.$1)
                  : null,
              child: _busy
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l.send),
            ),
          ],
        );
      },
    );
  }
}
