import 'dart:convert';
import 'dart:typed_data';

import 'package:handle/core/backups.dart';
import 'package:handle/core/vault_files.dart';

/// Notes in memory, with ways to make things go wrong.
class FakeFiles implements VaultFiles {
  /// Android's storage ignores capitals in names, but keeps them.
  String _real(String path) {
    final slash = path.lastIndexOf('/') + 1;
    for (final known in [...notes.keys, ...folders]) {
      if (known.toLowerCase() == path.toLowerCase()) return known;
      final folder = path.substring(0, slash).toLowerCase();
      if (slash > 0 && known.toLowerCase().startsWith(folder)) {
        return known.substring(0, slash) + path.substring(slash);
      }
    }
    return path;
  }

  /// Folders without notes, ending in `/`.
  final folders = <String>[];

  @override
  String id = 'vault';

  final notes = <String, Uint8List>{};
  final _modified = <String, int>{};
  int _clock = 0;
  bool lost = false;
  final reads = <String>[];
  int writes = 0;

  /// Runs before the read with this number, counting from 1.
  final beforeRead = <int, void Function()>{};

  /// Runs before the next write, like another app saving just then.
  void Function()? beforeWrite;

  /// Runs instead of a write. Later writes are normal again.
  void Function(String path, Uint8List bytes)? onWrite;

  void put(String path, Object content) {
    notes[path] = content is String
        ? utf8.encode(content)
        : Uint8List.fromList(content as List<int>);
    _modified[path] = ++_clock;
  }

  String text(String path) => utf8.decode(notes[path]!);

  @override
  Future<List<NoteStat>> list() async {
    if (lost) throw const VaultLost();
    return [
      for (final e in notes.entries)
        NoteStat(e.key, _modified[e.key]!, e.value.length),
    ];
  }

  @override
  Future<Uint8List> read(String path) async {
    reads.add(path);
    beforeRead.remove(reads.length)?.call();
    await Future<void>.delayed(Duration.zero);
    if (lost) throw const VaultLost();
    return notes[_real(path)] ?? (throw NoteMissing(path));
  }

  @override
  Future<Uint8List> peek(String path) {
    peeks++;
    return read(path);
  }

  int peeks = 0;

  int creates = 0;

  @override
  Future<void> create(String path) async {
    if (lost) throw const VaultLost();
    final real = _real(path);
    if (notes.containsKey(real)) throw const NoteChanged();
    creates++;
    put(real, '');
  }

  @override
  Future<void> write(
    String path,
    Uint8List bytes, {
    required Uint8List expected,
  }) async {
    path = _real(path);
    beforeWrite?.call();
    beforeWrite = null;
    if (lost) throw const VaultLost();
    if (!notes.containsKey(path)) throw NoteMissing(path);
    if (!sameBytes(notes[path]!, expected)) throw const NoteChanged();
    writes++;
    final instead = onWrite;
    onWrite = null;
    if (instead != null) return instead(path, bytes);
    put(path, bytes);
  }
}
