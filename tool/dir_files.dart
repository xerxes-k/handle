import 'dart:io';
import 'dart:typed_data';

import 'package:handle/core/backups.dart';
import 'package:handle/core/vault_files.dart';

/// A vault in an ordinary folder, for tests and timing on a computer.
class DirFiles implements VaultFiles {
  DirFiles(this.root);
  final Directory root;

  @override
  String get id => root.path;

  File _file(String path) => File('${root.path}/$path');

  @override
  Future<List<NoteStat>> list() async {
    if (!root.existsSync()) throw const VaultLost();
    final stats = <NoteStat>[];
    for (final f in root.listSync(recursive: true).whereType<File>()) {
      final s = f.statSync();
      stats.add(
        NoteStat(
          f.path.substring(root.path.length + 1),
          s.modified.millisecondsSinceEpoch,
          s.size,
        ),
      );
    }
    return stats;
  }

  @override
  Future<Uint8List> read(String path) async {
    if (!root.existsSync()) throw const VaultLost();
    if (!_file(path).existsSync()) throw NoteMissing(path);
    return _file(path).readAsBytes();
  }

  @override
  Future<Uint8List> peek(String path) => read(path);

  @override
  Future<void> create(String path) async {
    if (!root.existsSync()) throw const VaultLost();
    try {
      _file(path).parent.createSync();
      _file(path).createSync(exclusive: true);
    } on PathExistsException {
      throw const NoteChanged();
    }
  }

  @override
  Future<void> write(
    String path,
    Uint8List bytes, {
    required Uint8List expected,
  }) async {
    if (!_file(path).existsSync()) throw NoteMissing(path);
    if (!sameBytes(await _file(path).readAsBytes(), expected)) {
      throw const NoteChanged();
    }
    final f = await _file(path).open(mode: FileMode.append);
    try {
      await f.setPosition(0);
      await f.writeFrom(bytes);
      await f.truncate(bytes.length);
      await f.flush();
    } finally {
      await f.close();
    }
  }
}
