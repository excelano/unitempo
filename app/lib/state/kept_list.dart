// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// A list of strings kept between runs.
abstract interface class KeptList {
  Future<List<String>> read();
  Future<void> write(List<String> items);
}

/// A JSON list in the app's support folder, in the file [name].
class FileKeptList implements KeptList {
  FileKeptList(this.name);

  final String name;

  Future<File> get _file async =>
      File('${(await getApplicationSupportDirectory()).path}/$name');

  @override
  Future<List<String>> read() async {
    final file = await _file;
    if (!await file.exists()) return const [];
    return (jsonDecode(await file.readAsString()) as List).cast<String>();
  }

  @override
  Future<void> write(List<String> items) async {
    final file = await _file;
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(items));
  }
}

class MemoryKeptList implements KeptList {
  var items = <String>[];

  @override
  Future<List<String>> read() async => items;

  @override
  Future<void> write(List<String> items) async => this.items = items;
}
