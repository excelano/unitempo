// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../accounts/accounts.dart';
import '../app.dart';
import '../state/calendar_store.dart';

/// What is answered: the address that was invited, when it is one of the
/// user's, the invitation's attendees, the Message-ID of the invitation's
/// message when it came by mail, and the invitation as answered by a given
/// attendee address.
typedef AnswerSubject = ({
  String? invitedAddress,
  List<String> attendees,
  String? inReplyTo,
  String organizer,
  MailInvitation Function(String attendee) invitation,
});

/// The addresses of [attendees] to answer as: each once, ignoring case, in
/// the order given.
List<String> answerAttendees(List<String> attendees) {
  final seen = <String>{};
  return [
    for (final a in attendees)
      if (seen.add(a.toLowerCase())) a,
  ];
}

/// Sends the answer [message] from [sender], answering as [attendee].
typedef SendAnswer = Future<void> Function(
  MailMessage message,
  MailSender sender,
  String attendee,
);

/// Shows the answer as it will be sent by mail, with the address to send
/// it from, and sends it on confirmation; true once sent.
Future<bool> showMailAnswer(
  BuildContext context, {
  required Future<AnswerSubject> subject,
  required Response response,
  required SendAnswer send,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) =>
          _MailAnswer(subject: subject, response: response, send: send),
    ) ??
    false;

/// The answer to a copy in a calendar, which names its invited address.
AnswerSubject copySubject(MailInvitation invitation) => (
  invitedAddress: invitation.invitedAddress,
  attendees: const [],
  inReplyTo: null,
  organizer: invitation.organizer,
  invitation: (_) => invitation,
);

/// The answer to [subject] given by [attendee], threaded to the
/// invitation's message when the subject names one.
MailMessage answerMessage(
  AnswerSubject subject,
  String attendee,
  Response response, {
  required String from,
  required DateTime now,
  required TimeLocale locale,
}) => imipReply(
  subject.invitation(attendee),
  response,
  from: from,
  now: now,
  locale: locale,
  inReplyTo: subject.inReplyTo,
  references: [?subject.inReplyTo],
);

class _MailAnswer extends StatefulWidget {
  const _MailAnswer({
    required this.subject,
    required this.response,
    required this.send,
  });

  final Future<AnswerSubject> subject;
  final Response response;
  final SendAnswer send;

  @override
  State<_MailAnswer> createState() => _MailAnswerState();
}

class _MailAnswerState extends State<_MailAnswer> {
  Future<(AnswerSubject, List<MailSender>)>? _loading;
  MailSender? _sender;
  String? _attendee;
  var _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading != null) return;
    final scope = AppScope.of(context);
    _loading = () async {
      final (subject, senders) = await (
        widget.subject,
        scope.accounts.mailSenders(),
      ).wait;
      MailSender? from(String? address) => senders
          .where(
            (s) => s.account.address.toLowerCase() == address?.toLowerCase(),
          )
          .firstOrNull;
      _sender =
          from(subject.invitedAddress) ??
          from(scope.accounts.defaultReplyAddress) ??
          senders.firstOrNull;
      return (subject, senders);
    }();
  }

  /// The address the answer is given for: the invited one, else the
  /// attendee chosen, else the sender's own, as a new attendee.
  String _attendeeOf(AnswerSubject subject, MailSender sender) {
    final own = sender.account.address;
    if (subject.invitedAddress case final invited?) return invited;
    return answerAttendees(subject.attendees)
            .where(
              (a) => a == _attendee && a.toLowerCase() != own.toLowerCase(),
            )
            .firstOrNull ??
        own;
  }

  MailMessage _message(AnswerSubject subject, MailSender sender) =>
      answerMessage(
        subject,
        _attendeeOf(subject, sender),
        widget.response,
        from: sender.account.address,
        now: AppScope.of(context).nowUtc(),
        locale: context.invitationLocale,
      );

  Future<void> _send(AnswerSubject subject) async {
    final sender = _sender!;
    final l = context.l10n;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.send(
        _message(subject, sender),
        sender,
        _attendeeOf(subject, sender),
      );
      navigator.pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (e) {
          MailException(code: 535) => l.mailRefused(sender.account.address),
          MailException(:final refused?) => l.mailRecipientRefused(refused),
          AnswerNotSaved(cause: ProviderException(:final statusCode)) =>
            l.answerNotSaved('$statusCode'),
          AnswerNotSaved(:final cause) => l.actionFailed('$cause'),
          _ => l.actionFailed('$e'),
        };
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
              ((final subject, final senders)?, _) => SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.answerTo(subject.organizer)),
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
                          child: Text(_message(subject, sender).text),
                        ),
                      ),
                      if (subject.invitedAddress == null) ...[
                        const SizedBox(height: 12),
                        if (subject.attendees.isNotEmpty)
                          DropdownButtonFormField<String>(
                            key: ValueKey(sender.account.address),
                            initialValue: _attendeeOf(subject, sender),
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: l.answerAsAttendee,
                              border: const OutlineInputBorder(),
                            ),
                            items: [
                              DropdownMenuItem(
                                value: sender.account.address,
                                child: Text(
                                  l.answerAsNewAttendeeItem(
                                    sender.account.address,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              for (final a
                                  in answerAttendees(subject.attendees).where(
                                    (a) =>
                                        a.toLowerCase() !=
                                        sender.account.address.toLowerCase(),
                                  ))
                                DropdownMenuItem(
                                  value: a,
                                  child: Text(
                                    a,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: _busy
                                ? null
                                : (a) => setState(
                                    () => _attendee =
                                        a == sender.account.address ? null : a,
                                  ),
                          ),
                        if (_attendeeOf(subject, sender).toLowerCase() ==
                            sender.account.address.toLowerCase()) ...[
                          if (subject.attendees.isNotEmpty)
                            const SizedBox(height: 8),
                          Text(
                            l.answerAsNewAttendee(sender.account.address),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ] else if (sender.account.address.toLowerCase() !=
                          subject.invitedAddress!.toLowerCase()) ...[
                        const SizedBox(height: 12),
                        Text(
                          l.answerFromUninvited(
                            sender.account.address,
                            subject.invitedAddress!,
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
