// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../app.dart';
import 'calendar_label.dart';
import 'event_style.dart';
import 'mail_answer.dart';

/// An invitation held in Unitempo: what it is, the calendar it goes to,
/// and the answer, which sends it and, for Accept or Maybe, saves the copy.
class InvitationPage extends StatefulWidget {
  const InvitationPage({super.key, required this.uid});

  final String uid;

  @override
  State<InvitationPage> createState() => _InvitationPageState();
}

class _InvitationPageState extends State<InvitationPage> {
  /// The calendar the user chose; until then, the one [_calendar] picks.
  String? _chosenCalendar;

  /// The default calendar of the invited mail account, or of the default
  /// reply address's.
  String? _preferredCalendar;
  Future<String?>? _invited;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.of(context);
    final invitation = scope.invitations.byUid(widget.uid);
    if (invitation == null || _invited != null) return;
    _invited = () async {
      final senders = await scope.accounts.mailSenders();
      final invited = invitation.invitedAddress([
        for (final s in senders) s.account.address,
        for (final a in scope.accounts.accounts) a.email,
      ]);
      String? calendarOf(String? address) {
        final owner = address == null ? null : scope.accounts.ownerOf(address);
        return scope.accounts.mailAccounts
            .where((m) => m.address == owner)
            .firstOrNull
            ?.calendarId;
      }

      final preferred =
          calendarOf(invited) ?? calendarOf(scope.accounts.defaultReplyAddress);
      if (mounted) setState(() => _preferredCalendar = preferred);
      return invited;
    }();
  }

  /// The calendar the copy goes to: the one chosen, else the preferred
  /// one, else the first that keeps copies; null while none is known.
  String? _calendar(List<Calendar> calendars) =>
      calendars.where((c) => c.id == _chosenCalendar).firstOrNull?.id ??
      calendars.where((c) => c.id == _preferredCalendar).firstOrNull?.id ??
      calendars.firstOrNull?.id;

  Future<void> _answer(ReceivedInvitation invitation, Response response) async {
    final calendarId = _calendar(AppScope.of(context).store.copyCalendars);
    final invitations = AppScope.of(context).invitations;
    final navigator = Navigator.of(context);
    final organizer = invitation.organizer ?? '';
    final sent = await showMailAnswer(
      context,
      subject: _invited!.then(
        (invited) => (
          invitedAddress: invited,
          attendees: [for (final a in invitation.attendees) a.email],
          inReplyTo: invitations.messageIdOf(invitation.uid),
          organizer: organizer,
          invitation: invitation.mailInvitation,
        ),
      ),
      response: response,
      send: (message, sender, attendee) => invitations.answer(
        invitation,
        response,
        message: message,
        sender: sender,
        attendee: attendee,
        calendarId: calendarId ?? '',
      ),
    );
    if (sent) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.store, scope.invitations]),
      builder: (context, _) => _page(context),
    );
  }

  Widget _page(BuildContext context) {
    final l = context.l10n;
    final scope = AppScope.of(context);
    final theme = Theme.of(context);
    final locale = context.timeLocale;
    final invitation = scope.invitations.byUid(widget.uid);
    if (invitation == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l.invitation)),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(l.invitationGone),
        ),
      );
    }
    final calendars = scope.store.copyCalendars;
    final calendarId = _calendar(calendars);
    final minutes = invitation.endUtc.difference(invitation.startUtc).inMinutes;
    final canKeep = calendarId != null;
    return Scaffold(
      appBar: AppBar(title: Text(l.invitation)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(invitation.title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            invitation.allDay
                ? formatLongDate(
                    invitation.startUtc,
                    locale: locale,
                    year: true,
                  )
                : formatLong(invitation.startUtc, locale: locale),
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          if (invitation.allDay)
            Text(l.allDay)
          else ...[
            Text(l.untilTime(formatClock(invitation.endUtc), minutes)),
            if (context.showLocalTime)
              Text(
                localLabel(context, invitation.startUtc, scope.deviceZone),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
          const SizedBox(height: 16),
          if (invitation.organizer case final organizer?)
            _Line(Icons.person_outline, l.organizedBy(organizer)),
          if (invitation.repeats) _Line(Icons.repeat, l.pendingSeries),
          if (invitation.location case final location?)
            _Line(Icons.place_outlined, location),
          if (readDescription(invitation.description).notes case final notes?)
            _Line(Icons.notes_outlined, notes),
          const SizedBox(height: 16),
          if (calendars.isEmpty)
            Text(l.noCopyCalendar, style: theme.textTheme.bodySmall)
          else
            DropdownButtonFormField<String>(
              key: ValueKey(calendarId),
              initialValue: calendarId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l.calendarForEvent,
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final c in calendars)
                  DropdownMenuItem(
                    value: c.id,
                    child: Text(
                      calendarLabel(c, manyAccounts: scope.store.manyAccounts),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) => setState(() => _chosenCalendar = id),
            ),
          const SizedBox(height: 16),
          Text(l.awaitingAnswer, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: canKeep
                    ? () => _answer(invitation, Response.accepted)
                    : null,
                child: Text(l.accept),
              ),
              FilledButton.tonal(
                onPressed: canKeep
                    ? () => _answer(invitation, Response.tentative)
                    : null,
                child: Text(l.tentative),
              ),
              OutlinedButton(
                onPressed: () => _answer(invitation, Response.declined),
                child: Text(l.decline),
              ),
              TextButton(
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  await scope.invitations.dismiss(invitation);
                  navigator.pop();
                },
                child: Text(l.dismiss),
              ),
            ],
          ),
          if (invitation.attendees.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(l.attendees, style: theme.textTheme.titleSmall),
            for (final a in invitation.attendees)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(attendeeStatusIcon(a.status)),
                title: Text(a.name ?? a.email),
                subtitle: Text(attendeeStatusLabel(context, a.status)),
              ),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

/// The invitations held in Unitempo, in order of their start.
class PendingInvitationsPage extends StatelessWidget {
  const PendingInvitationsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final invitations = AppScope.of(context).invitations;
    final locale = context.timeLocale;
    return Scaffold(
      appBar: AppBar(title: Text(l.pendingInvitationsTitle)),
      body: ListenableBuilder(
        listenable: invitations,
        builder: (context, _) {
          final pending = [...invitations.pending]
            ..sort((a, b) => a.startUtc.compareTo(b.startUtc));
          if (pending.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.noPendingInvitations),
            );
          }
          return ListView(
            children: [
              for (final p in pending)
                ListTile(
                  leading: const Icon(Icons.mail_outline),
                  title: Text(p.title),
                  subtitle: Text(
                    '${formatLong(p.startUtc, locale: locale)} · '
                    '${p.organizer ?? ''}',
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => InvitationPage(uid: p.uid),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
