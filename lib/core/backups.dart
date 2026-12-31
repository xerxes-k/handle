import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Copies of notes taken before each write, in the app's private storage.
///
/// `<id>.old` is the original. While a write is unfinished there is also
/// `<id>.new`, what was being written, and `<id>.json`, naming the note. That
/// becomes `<id>.info` once the write is settled, or `<id>.bad` if unreadable.
class Backups {
  Backups(this.dir, {this.keep = 30});
  final Directory dir;
  final int keep;

  File _file(String id, String ext) => File('${dir.path}/$id.$ext');

  Future<PendingWrite> begin(
    String vault,
    String path,
    Uint8List before,
    Uint8List after,
    DateTime now,
  ) async {
    await dir.create(recursive: true);
    // Always after the newest one, even if the clock was set back, or that
    // would make this the oldest and the first to be deleted.
    var stamp = now.microsecondsSinceEpoch;
    final newest = int.tryParse((await _ids('old')).lastOrNull ?? '') ?? 0;
    if (stamp <= newest) stamp = newest + 1;
    final id = stamp.toString().padLeft(17, '0');
    final write = PendingWrite(id, vault, path, before, after, now);
    try {
      await _file(write.id, 'old').writeAsBytes(before, flush: true);
      await _file(write.id, 'new').writeAsBytes(after, flush: true);
      // Last, so a half-written backup is never used.
      await _record(write);
    } catch (_) {
      for (final ext in ['json', 'tmp', 'new', 'old']) {
        await _delete(_file(write.id, ext));
      }
      rethrow;
    }
    return write;
  }

  Future<void> _record(PendingWrite write) async {
    final tmp = _file(write.id, 'tmp');
    await tmp.writeAsString(
      jsonEncode({
        'vault': write.vault,
        'path': write.path,
        'handled': [...write.handled],
        'time': write.started.microsecondsSinceEpoch,
      }),
      flush: true,
    );
    await tmp.rename(_file(write.id, 'json').path);
  }

  /// Nothing more to do in this folder. The record stays for copies of it.
  Future<void> handledIn(PendingWrite write, String vault) async {
    write.handled.add(vault);
    await _record(write);
  }

  /// The write is settled. The original stays as a recent backup.
  Future<void> finish(PendingWrite write) async {
    final record = _file(write.id, 'json');
    if (await record.exists()) {
      await record.rename(_file(write.id, 'info').path);
    }
    await _delete(_file(write.id, 'new'));
    await _prune();
  }

  /// Writes that were cut off, and how many records could not be used. Those
  /// are set aside, so they are only counted once.
  Future<(List<PendingWrite>, int)> unfinished() async {
    if (!await dir.exists()) return (<PendingWrite>[], 0);
    final writes = <PendingWrite>[];
    var bad = 0;
    for (final id in await _ids('json')) {
      try {
        final json = jsonDecode(await _file(id, 'json').readAsString()) as Map;
        writes.add(
          PendingWrite(
            id,
            json['vault'] as String? ?? '',
            json['path'] as String,
            await _file(id, 'old').readAsBytes(),
            await _file(id, 'new').readAsBytes(),
            _time(json, id),
            {...?(json['handled'] as List?)?.cast<String>()},
          ),
        );
      } catch (e) {
        // One damaged record must not stop the others from being used.
        bad++;
        // If storage only failed for now, the next start can still use it.
        if (e is FileSystemException && e is! PathNotFoundException) continue;
        await _file(id, 'json').rename(_file(id, 'bad').path);
      }
    }
    return (writes, bad);
  }

  /// The originals still kept, newest first.
  Future<List<Backup>> recent() async {
    if (!await dir.exists()) return [];
    final found = <Backup>[];
    for (final id in (await _ids('old')).reversed) {
      if (int.tryParse(id) == null) continue;
      String? path;
      var time = _time(const {}, id);
      for (final ext in ['info', 'json']) {
        try {
          final text = await _file(id, ext).readAsString();
          final json = jsonDecode(text) as Map;
          path ??= json['path'] as String?;
          time = _time(json, id);
        } catch (_) {
          // Saved by an older version, or damaged. The copy is still useful.
        }
      }
      found.add(Backup(path, time, _file(id, 'old')));
    }
    return found;
  }

  /// Older records have no time of their own.
  static DateTime _time(Map<Object?, Object?> json, String id) =>
      DateTime.fromMicrosecondsSinceEpoch(
        json['time'] as int? ?? int.parse(id),
      );

  Future<List<String>> _ids(String ext) async {
    final names = await dir.list().map((f) => f.uri.pathSegments.last).toList();
    return [
      for (final n in names)
        if (n.endsWith('.$ext')) n.substring(0, n.length - ext.length - 1),
    ]..sort();
  }

  Future<void> _prune() async {
    final open = (await _ids('json')).toSet();
    final old = (await _ids('old')).where((id) => !open.contains(id)).toList();
    for (final id in old.take(old.length > keep ? old.length - keep : 0)) {
      for (final ext in ['old', 'new', 'tmp', 'info', 'bad']) {
        await _delete(_file(id, ext));
      }
    }
  }

  static Future<void> _delete(File f) async {
    if (await f.exists()) await f.delete();
  }
}

/// A note as it was before one change.
class Backup {
  const Backup(this.path, this.time, this._file);

  /// Null if it is no longer known.
  final String? path;
  final DateTime time;
  final File _file;

  Future<Uint8List> read() => _file.readAsBytes();
}

class PendingWrite {
  PendingWrite(
    this.id,
    this.vault,
    this.path,
    this.before,
    this.after,
    this.started, [
    Set<String>? handled,
  ]) : handled = handled ?? {};
  final String id;

  /// The folder it was in, as `VaultFiles.id`.
  final String vault;
  final String path;
  final Uint8List before;
  final Uint8List after;

  /// Folders where this has been dealt with. A copy of the vault may still
  /// need it, or the original if a copy was opened first.
  final Set<String> handled;

  final DateTime started;
}

bool sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Whether [found] is exactly what stopping Handle part-way leaves.
///
/// `VaultFiles.write` overwrites from the first byte and sets the length last.
/// A stopped write is the start of [after], then the rest of [before]. If the
/// repair of that was stopped too, the start of [before] comes first again. A
/// shorter file can't be ours: someone may have deleted lines on purpose.
bool isInterruptedWrite(Uint8List found, Uint8List before, Uint8List after) {
  if (found.length < before.length) return false;
  var n = 0;
  while (n < before.length && found[n] == before[n]) {
    n++;
  }
  while (n < found.length && n < after.length && found[n] == after[n]) {
    n++;
  }
  if (found.length > before.length) return n == found.length;
  for (; n < found.length; n++) {
    if (found[n] != before[n]) return false;
  }
  return true;
}
