import 'dart:typed_data';

/// The only way Handle touches notes. Android and tests each supply one.
/// Paths are relative to the vault and use `/`.
abstract interface class VaultFiles {
  /// Which folder this is. Every call must go to this folder, even if the user
  /// has picked another one since.
  String get id;

  /// Every `.md` file. Throws [VaultLost] if the folder can't be listed, and
  /// never returns a partial list.
  Future<List<NoteStat>> list();

  /// Throws [NoteMissing] if there is no such note.
  Future<Uint8List> read(String path);

  /// Like [read], but perhaps by a faster route. Only for showing notes: every
  /// read around a write must use [read].
  Future<Uint8List> peek(String path);

  /// Overwrites an existing note from its first byte, then sets its length.
  /// Must not empty the file first and must never create one: repairing an
  /// interrupted write depends on both. See `isInterruptedWrite`.
  ///
  /// Compares the note with [expected] as late as possible, and throws
  /// [NoteChanged] without writing if it differs.
  Future<void> write(
    String path,
    Uint8List bytes, {
    required Uint8List expected,
  });

  /// Makes a new, empty note, and its folder if needed. Throws [NoteChanged],
  /// leaving everything as it is, if there is already something at that path.
  Future<void> create(String path);
}

class NoteStat {
  const NoteStat(this.path, this.modified, this.size);
  final String path;
  final int modified;
  final int size;

  bool sameAs(NoteStat? o) =>
      o != null && o.modified == modified && o.size == size;
}

/// The vault folder was moved, renamed, or its permission is gone.
class VaultLost implements Exception {
  const VaultLost([this.detail = '']);
  final String detail;
  @override
  String toString() => 'VaultLost: $detail';
}

class NoteMissing implements Exception {
  const NoteMissing(this.path);
  final String path;
  @override
  String toString() => 'NoteMissing';
}

/// The note is not what it was a moment ago, so nothing was written.
class NoteChanged implements Exception {
  const NoteChanged();
}

/// Markdown files outside hidden folders and [excluded] folders.
bool isWantedNote(String path, {Set<String> excluded = const {}}) {
  if (!path.toLowerCase().endsWith('.md')) return false;
  if (path.split('/').any((part) => part.startsWith('.'))) return false;
  return !excluded.any((folder) => path.startsWith('$folder/'));
}
