// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'mail.dart';

/// How many messages one FETCH of structures asks for, keeping the command
/// line short.
const _uidsPerFetch = 500;

/// Ascending [uids] as an IMAP sequence set, each run written `first:last`.
String _uidSet(List<int> uids) {
  final runs = <String>[];
  for (var i = 0; i < uids.length;) {
    var j = i;
    while (j + 1 < uids.length && uids[j + 1] == uids[j] + 1) {
      j++;
    }
    runs.add(j == i ? '${uids[i]}' : '${uids[i]}:${uids[j]}');
    i = j + 1;
  }
  return runs.join(',');
}

/// One connection to an IMAP server: lines, and the bytes of a literal.
abstract interface class ImapChannel {
  Future<String> readLine();
  Future<List<int>> readBytes(int count);
  void write(String data);
  Future<void> close();
}

typedef ImapConnect = Future<ImapChannel> Function(MailServer server);

/// Where a calendar sits in a message: its section, as `BODY[...]` names
/// it, how its bytes are encoded, and the message's Message-ID header as it
/// gives it, when it has one.
typedef CalendarPart = ({
  String section,
  String encoding,
  String charset,
  String? messageId,
});

/// An inbox as SELECT reports it.
typedef Inbox = ({int uidValidity, int exists});

/// The commands Unitempo needs from an IMAP server (RFC 3501) to find
/// invitations in an inbox and mark the ones it handled. Only TLS from the
/// first byte is spoken, as port 993 serves it.
final class ImapSession {
  ImapSession._(this._channel);

  /// Opens the TLS connection to [server].
  static Future<ImapChannel> connect(MailServer server) =>
      _SocketChannel.open(server);

  /// Connects and logs in; a refused login is a [MailException].
  static Future<ImapSession> open(
    MailServer server, {
    required String username,
    required String password,
    ImapConnect? connect,
  }) async {
    final channel = await (connect ?? ImapSession.connect)(server);
    final session = ImapSession._(channel);
    try {
      final greeting = await channel.readLine();
      if (!greeting.startsWith('* OK') && !greeting.startsWith('* PREAUTH')) {
        throw MailException(0, greeting);
      }
      await session._command('LOGIN ${_quote(username)} ${_quote(password)}');
      return session;
    } on Object {
      await channel.close();
      rethrow;
    }
  }

  final ImapChannel _channel;
  var _tags = 0;

  Future<Inbox> selectInbox() async {
    final untagged = await _command('SELECT INBOX');
    var uidValidity = 0;
    var exists = 0;
    for (final line in untagged) {
      final text = line.text;
      if (RegExp(r'^\* (\d+) EXISTS').firstMatch(text) case final m?) {
        exists = int.parse(m[1]!);
      }
      if (RegExp(r'\[UIDVALIDITY (\d+)\]').firstMatch(text) case final m?) {
        uidValidity = int.parse(m[1]!);
      }
    }
    return (uidValidity: uidValidity, exists: exists);
  }

  /// The UIDs of the messages matching [criteria], a SEARCH key list.
  Future<List<int>> searchUids(String criteria) async => [
    for (final line in await _command('UID SEARCH $criteria'))
      if (line.text.startsWith('* SEARCH'))
        for (final n in line.text.substring(8).trim().split(' '))
          ?int.tryParse(n),
  ];

  /// The calendar part of each of [uids] that has one: its `text/calendar`
  /// part, or else an `application/ics` attachment, which mail clients
  /// often add beside it with the same text, with the message's Message-ID.
  Future<Map<int, CalendarPart>> calendarParts(List<int> uids) async {
    final found = <int, CalendarPart>{};
    final sorted = [...uids]..sort();
    for (var i = 0; i < sorted.length; i += _uidsPerFetch) {
      final end = min(i + _uidsPerFetch, sorted.length);
      await _findCalendarParts(sorted.sublist(i, end), found);
    }
    return found;
  }

  /// Fills [found] with the calendar parts of [uids], given in order.
  Future<void> _findCalendarParts(
    List<int> uids,
    Map<int, CalendarPart> found,
  ) async {
    for (final line in await _command(
      'UID FETCH ${_uidSet(uids)} '
      '(BODYSTRUCTURE BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])',
    )) {
      final items = _fetchItems(line);
      if (items == null) continue;
      final uid = int.tryParse('${items['UID']}');
      final structure = items['BODYSTRUCTURE'];
      if (uid == null || structure is! List) continue;
      final parts = <(String, _Placed)>[];
      _walk(structure, '', parts);
      final best =
          parts.where((p) => p.$1 == 'text/calendar').firstOrNull ??
          parts.firstOrNull;
      if (best == null) continue;
      final header = items['BODY[HEADER.FIELDS (MESSAGE-ID)]'];
      found[uid] = (
        section: best.$2.section,
        encoding: best.$2.encoding,
        charset: best.$2.charset,
        messageId: header is Uint8List ? _messageId(header) : null,
      );
    }
  }

  /// The text of [part] of message [uid], read without marking it seen.
  Future<String> fetchPart(int uid, CalendarPart part) async {
    for (final line in await _command(
      'UID FETCH $uid (BODY.PEEK[${part.section}])',
    )) {
      final items = _fetchItems(line);
      final body = items?['BODY[${part.section}]'];
      if (body == null) continue;
      final bytes = body is Uint8List ? body : utf8.encode('$body');
      final decoded = switch (part.encoding.toLowerCase()) {
        'base64' => base64.decode(
          String.fromCharCodes(bytes).replaceAll(RegExp(r'\s'), ''),
        ),
        'quoted-printable' => _quotedPrintable(bytes),
        _ => bytes,
      };
      return part.charset.toLowerCase() == 'utf-8' ||
              part.charset.toLowerCase() == 'us-ascii'
          ? utf8.decode(decoded, allowMalformed: true)
          : latin1.decode(decoded, allowInvalid: true);
    }
    throw MailException(0, 'message $uid has no part ${part.section}');
  }

  /// Those of [uids] whose flags carry [keyword], read from the flags
  /// themselves: iCloud Mail keeps keywords but does not search for them.
  Future<Set<int>> withKeyword(List<int> uids, String keyword) async {
    final found = <int>{};
    final sorted = [...uids]..sort();
    for (var i = 0; i < sorted.length; i += _uidsPerFetch) {
      final end = min(i + _uidsPerFetch, sorted.length);
      for (final line in await _command(
        'UID FETCH ${_uidSet(sorted.sublist(i, end))} (FLAGS)',
      )) {
        final items = _fetchItems(line);
        final uid = int.tryParse('${items?['UID']}');
        final flags = items?['FLAGS'];
        if (uid != null && flags is List && flags.contains(keyword)) {
          found.add(uid);
        }
      }
    }
    return found;
  }

  Future<void> addKeyword(int uid, String keyword) =>
      _command('UID STORE $uid +FLAGS.SILENT ($keyword)');

  /// The mailbox that holds sent mail: the one the server marks `\Sent`, or
  /// else one with a usual name; null when there is none.
  Future<String?> sentMailbox() async {
    final names = <String>[];
    String? marked;
    for (final line in await _command('LIST "" "*"')) {
      if (!line.text.startsWith('* LIST ')) continue;
      final values = _Parser(line.text.substring(7), line.literals);
      final attributes = values.value();
      values.value();
      final name = values.value();
      if (attributes is! List || name is! String) continue;
      names.add(name);
      if (attributes.any((a) => '$a'.toLowerCase() == r'\sent')) {
        marked ??= name;
      }
    }
    if (marked != null) return marked;
    for (final usual in _usualSentNames) {
      for (final name in names) {
        if (name.toLowerCase() == usual) return name;
      }
    }
    return null;
  }

  /// Stores [message] in [mailbox] as read, dated [date] when given.
  Future<void> append(String mailbox, String message, {DateTime? date}) {
    final stamp = date == null ? '' : ' "${_dateTime(date)}"';
    return _command(
      'APPEND ${_quote(mailbox)} (\\Seen)$stamp '
      '{${utf8.encode(message).length}}',
      literal: message,
    );
  }

  /// Waits in IDLE for up to [limit]; true when the server reported a
  /// change to the inbox before then.
  Future<bool> idle(Duration limit) async {
    final tag = _tag();
    _channel.write('$tag IDLE\r\n');
    final ready = await _channel.readLine();
    if (!ready.startsWith('+')) throw MailException(0, ready);
    final deadline = DateTime.now().add(limit);
    var pending = _channel.readLine();
    var changed = false;
    while (true) {
      final left = deadline.difference(DateTime.now());
      final line = await Future.any<String?>([
        pending,
        Future.delayed(left.isNegative ? Duration.zero : left, () => null),
      ]);
      if (line == null) break;
      if (RegExp(r'^\* \d+ (EXISTS|EXPUNGE|RECENT)').hasMatch(line)) {
        changed = true;
        pending = Future.value('');
        break;
      }
      pending = _channel.readLine();
    }
    _channel.write('DONE\r\n');
    var line = await pending;
    while (!line.startsWith('$tag ')) {
      line = await _channel.readLine();
    }
    if (!line.startsWith('$tag OK')) throw MailException(0, line);
    return changed;
  }

  /// Drops the connection at once, without logging out; an IDLE under way
  /// ends with a [MailException].
  Future<void> abort() => _channel.close();

  Future<void> close() async {
    try {
      await _command('LOGOUT');
    } on Object {
      // Leaving anyway.
    }
    await _channel.close();
  }

  String _tag() => 'A${++_tags}';

  /// Sends [command] and returns its untagged responses, each with its
  /// literals, once the tagged OK arrives. A [literal] is sent when the
  /// server asks for it with a `+`.
  Future<List<_Response>> _command(String command, {String? literal}) async {
    final tag = _tag();
    _channel.write('$tag $command\r\n');
    final untagged = <_Response>[];
    while (true) {
      final response = await _readResponse();
      if (response.text.startsWith('+') && literal != null) {
        _channel.write('$literal\r\n');
        literal = null;
        continue;
      }
      if (response.text.startsWith('$tag ')) {
        final status = response.text.substring(tag.length + 1);
        if (!status.startsWith('OK')) {
          throw MailException(0, status.replaceFirst(RegExp(r'^\w+ '), ''));
        }
        return untagged;
      }
      untagged.add(response);
    }
  }

  /// One response, with each literal read in full: its text holds `{n}`
  /// where a literal stood, and the literals follow in order.
  Future<_Response> _readResponse() async {
    final text = StringBuffer();
    final literals = <Uint8List>[];
    while (true) {
      final line = await _channel.readLine();
      text.write(line);
      final m = RegExp(r'\{(\d+)\}$').firstMatch(line);
      if (m == null) return _Response(text.toString(), literals);
      literals.add(
        Uint8List.fromList(await _channel.readBytes(int.parse(m[1]!))),
      );
    }
  }
}

final class _Response {
  _Response(this.text, this.literals);

  final String text;
  final List<Uint8List> literals;
}

/// The items of a `* n FETCH (...)` response, by name.
Map<String, Object?>? _fetchItems(_Response response) {
  final m = RegExp(r'^\* \d+ FETCH ').firstMatch(response.text);
  if (m == null) return null;
  final values = _Parser(
    response.text.substring(m.end),
    response.literals,
  ).value();
  if (values is! List) return null;
  return {
    for (var i = 0; i + 1 < values.length; i += 2)
      '${values[i]}'.toUpperCase(): values[i + 1],
  };
}

/// The value of the Message-ID header in [header], trimmed; null when there
/// is none.
String? _messageId(Uint8List header) {
  final unfolded = latin1
      .decode(header, allowInvalid: true)
      .replaceAll(RegExp(r'\r?\n[ \t]+'), ' ');
  final value = RegExp(
    r'^message-id:(.*)$',
    caseSensitive: false,
    multiLine: true,
  ).firstMatch(unfolded)?[1]?.trim();
  return value == null || value.isEmpty ? null : value;
}

typedef _Placed = ({String section, String encoding, String charset});

/// Collects the calendar parts of a BODYSTRUCTURE, numbering sections as
/// RFC 3501 does.
void _walk(List<Object?> part, String section, List<(String, _Placed)> found) {
  if (part.isNotEmpty && part.first is List) {
    var n = 0;
    for (final child in part) {
      if (child is! List) break;
      n++;
      _walk(child, section.isEmpty ? '$n' : '$section.$n', found);
    }
    return;
  }
  if (part.length < 6) return;
  final type = '${part[0]}'.toLowerCase();
  final subtype = '${part[1]}'.toLowerCase();
  if (!((type == 'text' && subtype == 'calendar') ||
      (type == 'application' && subtype == 'ics'))) {
    return;
  }
  final params = part[2] is List ? part[2]! as List : const [];
  var charset = 'utf-8';
  for (var i = 0; i + 1 < params.length; i += 2) {
    if ('${params[i]}'.toLowerCase() == 'charset') charset = '${params[i + 1]}';
  }
  found.add((
    '$type/$subtype',
    (
      section: section.isEmpty ? '1' : section,
      encoding: '${part[5]}',
      charset: charset,
    ),
  ));
}

/// Reads IMAP values: atoms, quoted strings, NIL, parenthesized lists and
/// literals, which stand in the text as `{n}`.
final class _Parser {
  _Parser(this.text, this.literals);

  final String text;
  final List<Uint8List> literals;
  var _at = 0;
  var _literal = 0;

  Object? value() {
    _skipSpaces();
    if (_at >= text.length) return null;
    final c = text[_at];
    if (c == '(') {
      _at++;
      final list = <Object?>[];
      while (true) {
        _skipSpaces();
        if (_at >= text.length) return list;
        if (text[_at] == ')') {
          _at++;
          return list;
        }
        list.add(value());
      }
    }
    if (c == '"') {
      final out = StringBuffer();
      _at++;
      while (_at < text.length && text[_at] != '"') {
        if (text[_at] == r'\') _at++;
        out.write(text[_at++]);
      }
      _at++;
      return out.toString();
    }
    if (c == '{') {
      _at = text.indexOf('}', _at) + 1;
      return literals[_literal++];
    }
    final start = _at;
    var depth = 0;
    while (_at < text.length) {
      final ch = text[_at];
      if (ch == '[') depth++;
      if (ch == ']') depth--;
      if (depth == 0 && (ch == ' ' || ch == '(' || ch == ')')) break;
      _at++;
    }
    final atom = text.substring(start, _at);
    return atom.toUpperCase() == 'NIL' ? null : atom;
  }

  void _skipSpaces() {
    while (_at < text.length && text[_at] == ' ') {
      _at++;
    }
  }
}

const _usualSentNames = [
  'sent',
  'inbox.sent',
  'sent messages',
  'sent items',
  'sent mail',
  'gesendet',
  'gesendete objekte',
  'gesendete elemente',
];

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec', //
];

/// [moment] as an IMAP date-time, in UTC.
String _dateTime(DateTime moment) {
  final utc = moment.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(utc.day)}-${_months[utc.month - 1]}-${utc.year} '
      '${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)} +0000';
}

String _quote(String s) =>
    '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

List<int> _quotedPrintable(List<int> bytes) {
  final out = <int>[];
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i];
    if (b != 0x3D) {
      out.add(b);
      continue;
    }
    if (i + 2 < bytes.length && bytes[i + 1] == 0x0D && bytes[i + 2] == 0x0A) {
      i += 2;
      continue;
    }
    if (i + 1 < bytes.length && bytes[i + 1] == 0x0A) {
      i += 1;
      continue;
    }
    if (i + 2 < bytes.length) {
      final hex = int.tryParse(
        String.fromCharCodes(bytes.sublist(i + 1, i + 3)),
        radix: 16,
      );
      if (hex != null) {
        out.add(hex);
        i += 2;
        continue;
      }
    }
    out.add(b);
  }
  return out;
}

final class _SocketChannel implements ImapChannel {
  _SocketChannel(this._socket) {
    _socket.listen(
      (data) {
        _buffer.addAll(data);
        _wake();
      },
      onError: (Object e) {
        _error = e;
        _wake();
      },
      onDone: () {
        _done = true;
        _wake();
      },
    );
  }

  static Future<ImapChannel> open(MailServer server) async => _SocketChannel(
    await SecureSocket.connect(
      server.host,
      server.port,
      timeout: const Duration(seconds: 30),
    ),
  );

  final SecureSocket _socket;
  final _buffer = <int>[];
  Object? _error;
  var _done = false;
  Completer<void>? _waiting;

  void _wake() {
    _waiting?.complete();
    _waiting = null;
  }

  Future<void> _more() {
    if (_error case final e?) throw e;
    if (_done) throw const MailException(0, 'the server closed the connection');
    return (_waiting = Completer()).future;
  }

  @override
  Future<String> readLine() async {
    while (true) {
      for (var i = 0; i + 1 < _buffer.length; i++) {
        if (_buffer[i] == 13 && _buffer[i + 1] == 10) {
          final line = utf8.decode(_buffer.sublist(0, i), allowMalformed: true);
          _buffer.removeRange(0, i + 2);
          return line;
        }
      }
      await _more();
    }
  }

  @override
  Future<List<int>> readBytes(int count) async {
    while (_buffer.length < count) {
      await _more();
    }
    final bytes = _buffer.sublist(0, count);
    _buffer.removeRange(0, count);
    return bytes;
  }

  @override
  void write(String data) => _socket.write(data);

  @override
  Future<void> close() async => _socket.destroy();
}
