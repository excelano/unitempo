// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../accounts/accounts.dart';
import '../app.dart';
import 'calendar_label.dart';

/// Adds a mail account on its own servers, or edits [editing], keeping it
/// once its outgoing server accepts the password.
Future<void> showMailAccountDialog(
  BuildContext context, {
  ServerMailAccount? editing,
}) => showDialog<void>(
  context: context,
  builder: (_) => _MailAccountDialog(editing: editing),
);

const _ports = {MailSecurity.tls: 465, MailSecurity.startTls: 587};

class _MailAccountDialog extends StatefulWidget {
  const _MailAccountDialog({this.editing});

  final ServerMailAccount? editing;

  @override
  State<_MailAccountDialog> createState() => _MailAccountDialogState();
}

class _MailAccountDialogState extends State<_MailAccountDialog> {
  late final ServerMailAccount? _old = widget.editing;
  late final _address = TextEditingController(text: _old?.address);
  final _password = TextEditingController();
  late final _outgoing = TextEditingController(text: _old?.outgoing.host);
  late final _outgoingPort = TextEditingController(
    text: '${_old?.outgoing.port ?? _ports[MailSecurity.tls]}',
  );
  late var _security = _old?.outgoing.security ?? MailSecurity.tls;
  late final _aliases = TextEditingController(text: _old?.aliases.join(', '));
  late final _username = TextEditingController(
    text: _old == null || _old.username == _old.address ? '' : _old.username,
  );
  late final _incoming = TextEditingController(
    text: _old == null || _old.incoming.host == _old.outgoing.host
        ? ''
        : _old.incoming.host,
  );
  late final _incomingPort = TextEditingController(
    text: '${_old?.incoming.port ?? 993}',
  );
  String? _calendarId;
  late var _watch = _old?.watchInbox ?? true;
  var _busy = false;
  String? _error;
  String? _aliasError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final calendars = AppScope.of(context).store.writableCalendars;
    _calendarId ??=
        calendars.where((c) => c.id == _old?.calendarId).firstOrNull?.id ??
        calendars.firstOrNull?.id;
  }

  @override
  void dispose() {
    for (final c in [
      _address,
      _aliases,
      _password,
      _outgoing,
      _outgoingPort,
      _username,
      _incoming,
      _incomingPort,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _complete =>
      _address.text.contains('@') &&
      _outgoing.text.trim().isNotEmpty &&
      int.tryParse(_outgoingPort.text) != null &&
      int.tryParse(_incomingPort.text) != null &&
      (_password.text.isNotEmpty || _old != null);

  void _setSecurity(MailSecurity security) => setState(() {
    if (int.tryParse(_outgoingPort.text) == _ports[_security]) {
      _outgoingPort.text = '${_ports[security]}';
    }
    _security = security;
  });

  Future<void> _save() async {
    final l = context.l10n;
    final accounts = AppScope.of(context).accounts;
    final navigator = Navigator.of(context);
    final address = _address.text.trim().toLowerCase();
    final outgoing = _outgoing.text.trim();
    final incoming = _incoming.text.trim();
    final username = _username.text.trim();
    final aliases = _aliases.text
        .split(RegExp(r'[\s,;]+'))
        .where((a) => a.isNotEmpty)
        .toList();
    if (aliases.where((a) => !a.contains('@')).firstOrNull
        case final invalid?) {
      setState(() => _aliasError = l.mailAliasInvalid(invalid));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _aliasError = null;
    });
    try {
      await accounts.addMailAccount(
        ServerMailAccount(
          address: address,
          outgoing: MailServer(
            host: outgoing,
            port: int.parse(_outgoingPort.text),
            security: _security,
          ),
          incoming: MailServer(
            host: incoming.isEmpty ? outgoing : incoming,
            port: int.parse(_incomingPort.text),
            security: MailSecurity.tls,
          ),
          username: username.isEmpty ? address : username,
          password: _password.text.isEmpty ? _old!.password : _password.text,
          calendarId: _calendarId,
          watchInbox: _watch,
          aliases: aliases,
        ),
      );
      if (_old != null && _old.address != address) {
        await accounts.removeMailAccount(_old);
      }
      navigator.pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is MailException && e.code == 535
            ? l.mailRefused(address)
            : l.actionFailed('$e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final store = AppScope.of(context).store;
    InputDecoration field(String label, {String? helper, String? error}) =>
        InputDecoration(
          labelText: label,
          helperText: helper,
          errorText: error,
          helperMaxLines: 2,
          border: const OutlineInputBorder(),
        );
    TextField text(
      TextEditingController controller,
      String label, {
      String? helper,
      String? error,
      bool secret = false,
      TextInputType? keyboard,
    }) => TextField(
      controller: controller,
      enabled: !_busy,
      obscureText: secret,
      autocorrect: false,
      enableSuggestions: !secret,
      keyboardType: keyboard,
      decoration: field(label, helper: helper, error: error),
      onChanged: (_) => setState(() {}),
    );
    const gap = SizedBox(height: 12);

    return AlertDialog(
      title: Text(
        _old == null ? l.addMailAccountTitle : l.editMailAccountTitle,
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.mailAccountHelp, style: theme.textTheme.bodySmall),
              gap,
              text(
                _address,
                l.emailAddress,
                keyboard: TextInputType.emailAddress,
              ),
              gap,
              text(
                _aliases,
                l.mailAliases,
                helper: l.mailAliasesHelp,
                error: _aliasError,
                keyboard: TextInputType.emailAddress,
              ),
              gap,
              text(
                _password,
                l.password,
                secret: true,
                helper: _old == null ? null : l.keepPassword,
              ),
              gap,
              text(
                _outgoing,
                l.outgoingServer,
                helper: l.outgoingServerHelp,
                keyboard: TextInputType.url,
              ),
              gap,
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<MailSecurity>(
                      initialValue: _security,
                      decoration: field(l.security),
                      items: [
                        DropdownMenuItem(
                          value: MailSecurity.tls,
                          child: Text(l.securityTls),
                        ),
                        DropdownMenuItem(
                          value: MailSecurity.startTls,
                          child: Text(l.securityStartTls),
                        ),
                      ],
                      onChanged: _busy ? null : (s) => _setSecurity(s!),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 110,
                    child: text(
                      _outgoingPort,
                      l.port,
                      keyboard: TextInputType.number,
                    ),
                  ),
                ],
              ),
              gap,
              text(_username, l.userName, helper: l.userNameHelp),
              gap,
              Row(
                children: [
                  Expanded(
                    child: text(
                      _incoming,
                      l.incomingServer,
                      helper: l.incomingServerHelp,
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 110,
                    child: text(
                      _incomingPort,
                      l.port,
                      keyboard: TextInputType.number,
                    ),
                  ),
                ],
              ),
              if (store.writableCalendars.isNotEmpty) ...[
                gap,
                DropdownButtonFormField<String>(
                  initialValue: _calendarId,
                  isExpanded: true,
                  decoration: field(
                    l.invitationCalendar,
                    helper: l.invitationCalendarHelp,
                  ),
                  items: [
                    for (final c in store.writableCalendars)
                      DropdownMenuItem(
                        value: c.id,
                        child: Text(
                          calendarLabel(c, manyAccounts: store.manyAccounts),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (id) => setState(() => _calendarId = id),
                ),
              ],
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _watch,
                title: Text(l.watchInbox),
                subtitle: Text(l.watchInboxHelp),
                onChanged: _busy
                    ? null
                    : (on) => setState(() => _watch = on ?? false),
              ),
              if (_error case final error?) ...[
                gap,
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
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _complete && !_busy ? _save : null,
          child: _busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l.save),
        ),
      ],
    );
  }
}
