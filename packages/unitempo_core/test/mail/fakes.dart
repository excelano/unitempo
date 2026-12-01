// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:unitempo_core/unitempo_core.dart';

/// An IMAP server that answers each command from [script] in turn and
/// records what the client wrote. A reply is the server's text with CRLF
/// line ends; a literal is written as `{n}` and the n bytes after it.
class FakeImap implements ImapChannel {
  FakeImap(this.script);

  /// The greeting first, then one reply per command written.
  final List<String> script;
  final written = <String>[];
  var closed = false;
  var _next = 0;
  List<int> _buffer = [];

  void _fill() {
    if (_buffer.isEmpty && _next < script.length) {
      _buffer = utf8.encode(script[_next++]);
    }
  }

  @override
  Future<String> readLine() async {
    _fill();
    final end = String.fromCharCodes(_buffer).indexOf('\r\n');
    if (end < 0) throw StateError('script ran out');
    final line = utf8.decode(_buffer.sublist(0, end));
    _buffer = _buffer.sublist(end + 2);
    return line;
  }

  @override
  Future<List<int>> readBytes(int count) async {
    _fill();
    final bytes = _buffer.sublist(0, count);
    _buffer = _buffer.sublist(count);
    return bytes;
  }

  @override
  void write(String data) => written.add(data);

  @override
  Future<void> close() async => closed = true;
}

/// A mail server that answers each command from [script] in turn and
/// records what the client wrote.
class FakeChannel implements SmtpChannel {
  FakeChannel(this.script);

  /// The server's replies: the greeting first, then one per command.
  final List<String> script;
  final written = <String>[];
  var secured = false;
  var closed = false;
  var _next = 0;
  final _pending = <String>[];

  @override
  Future<String> readLine() async {
    if (_pending.isEmpty) _pending.addAll(script[_next++].split('\n'));
    return _pending.removeAt(0);
  }

  @override
  void write(String data) => written.add(data);

  @override
  Future<void> startTls() async => secured = true;

  @override
  Future<void> close() async => closed = true;
}
