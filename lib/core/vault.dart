import 'dart:async';
import 'dart:typed_data';

import 'backups.dart';
import 'event_line.dart';
import 'links.dart';
import 'memo_lines.dart';
import 'note.dart';
import 'reminder.dart';
import 'todo_line.dart';
import 'vault_files.dart';

enum EditResult {
  saved,

  /// This line is already being changed; the tap was dropped.
  ignored,

  // Nothing was written:
  lineChanged,
  ambiguous,
  noteMissing,
  notUtf8,
  repeats,

  /// The result would not read back as asked, such as a date Tasks can't read.
  unsafe,

  /// Lines below the event belong to it, so it isn't deleted.
  hasLinesBelow,

  /// Part of the memo would be something else, or change what is around it.
  notOneMemo,

  /// The file ends inside a code block, so a new line there wouldn't count.
  endsInCode,
  readFailed,
  backupFailed,
  writeFailed,

  /// Another app changed the note at the same moment, so it was left as it is.
  changedMeanwhile,

  /// The write went wrong and the original was put back.
  restored,

  /// The write went wrong and the note needs attention. A backup is kept.
  notRestored,
}

enum Recovery { repaired, changedSince, missing, failed, badRecord }

class ScanResult {
  const ScanResult(
    this.notes,
    this.reread,
    this.unreadable,
    this.repairs,
    this.time,
  );
  final int notes;
  final int reread;

  /// Notes that couldn't be read or aren't valid UTF-8.
  final List<String> unreadable;

  /// What happened to notes that were waiting for a repair.
  final List<(String, Recovery)> repairs;
  final Duration time;
}

/// Reads todos, events and memos from a vault and changes them, one operation at a
/// time.
class Vault {
  Vault(
    this._files,
    this._backups, {
    DateTime Function()? now,
    this.excluded = const {},
  }) : _now = now ?? DateTime.now;

  /// Where new todos go, at the top of the vault.
  static const todoFile = '_todo_fromhandle.md';

  static const memoFile = memoNote;

  /// Where a new event goes: a file for each month.
  static String eventFile(String date) => 'events/${date.substring(0, 7)}.md';

  final VaultFiles _files;
  final Backups _backups;
  final DateTime Function() _now;
  final Set<String> excluded;

  final _notes = <String, (NoteStat?, List<Todo>, List<Event>, List<Memo>)>{};

  final _unreadable = <String>{};

  /// When a note last changed, as of the last [scan].
  DateTime? lastChange;

  /// Notes that couldn't be read or aren't valid UTF-8.
  List<String> get unreadable => _unreadable.toList()..sort();

  /// How many notes there are, readable or not.
  int get noteCount => _notes.length + _unreadable.length;

  /// Path and text of each line ticked since this vault was opened.
  final tickedHere = <(String, String)>{};

  final _busy = <(String, int)>{};

  /// Notes still waiting for a repair. Editing one would spoil the repair.
  final _damaged = <String>{};
  Future<void> _last = Future.value();

  /// Every open and done todo, by note path and then line.
  List<Todo> get todos => [
    for (final path in _notes.keys.toList()..sort()) ..._notes[path]!.$2,
  ];

  /// Every event, by note path and then line.
  List<Event> get events => eventIndex.events;

  /// Kept until a note changes.
  EventIndex get eventIndex => _eventIndex ??= EventIndex([
    for (final path in _notes.keys.toList()..sort()) ..._notes[path]!.$3,
  ]);
  EventIndex? _eventIndex;

  /// Every memo, newest first: new ones go at the end of the note.
  List<Memo> get memos => [
    for (final note in _notes.values) ...note.$4.reversed,
  ];

  /// Every note, readable or not, in no order.
  List<String> get paths => [..._notes.keys, ..._unreadable];

  /// Reads new and changed notes and drops deleted ones.
  Future<ScanResult> scan() => _inTurn(() async {
    final clock = Stopwatch()..start();
    final repairs = _damaged.isEmpty
        ? const <(String, Recovery)>[]
        : await _recover();
    final stats = [
      for (final s in await _files.list())
        if (isWantedNote(s.path, excluded: excluded)) s,
    ];
    final present = {for (final s in stats) s.path};
    final newest = stats.fold(0, (t, s) => s.modified > t ? s.modified : t);
    lastChange = newest == 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(newest);
    _eventIndex = null;
    _notes.removeWhere((path, _) => !present.contains(path));
    _unreadable.removeWhere((path) => !present.contains(path));

    final changed = [
      for (final s in stats)
        if (!s.sameAs(_notes[s.path]?.$1)) s,
    ];
    var next = 0;
    Future<void> worker() async {
      while (next < changed.length) {
        final stat = changed[next++];
        await _show(stat.path, stat);
      }
    }

    await Future.wait([for (var i = 0; i < 16; i++) worker()]);
    return ScanResult(
      stats.length,
      changed.length,
      unreadable,
      repairs,
      clock.elapsed,
    );
  });

  /// Reads only [paths], which another app has just changed.
  Future<void> update(Iterable<String> paths) => _inTurn(() async {
    for (final path in paths) {
      // No stat, so the next scan reads it again.
      if (isWantedNote(path, excluded: excluded)) await _show(path, null);
    }
  });

  void _keep(String path, NoteStat? stat, Note note) {
    _eventIndex = null;
    _notes[path] = (stat, note.todos, note.events, note.memos);
    _unreadable.remove(path);
  }

  /// Reads a note for the list.
  Future<void> _show(String path, NoteStat? stat) async {
    try {
      final bytes = await _files.peek(path);
      _keep(path, stat, Note.parse(path, bytes));
    } on VaultLost {
      rethrow;
    } on NoteMissing {
      _eventIndex = null;
      _notes.remove(path);
      _unreadable.remove(path);
    } catch (_) {
      // Not remembered, so every scan tries again.
      _eventIndex = null;
      _notes.remove(path);
      _unreadable.add(path);
    }
  }

  /// Ticks or unticks [todo] in its note, or explains why it didn't.
  Future<EditResult> setDone(Todo todo, bool done) async {
    if (todo.parsed.done == done) return EditResult.ignored;
    final today = isoDate(_now());
    return _editTodo(
      todo,
      (line) => done ? line.tick(today) : line.untick(),
      done: done,
    );
  }

  /// Sets, changes or removes the due date of an open todo.
  Future<EditResult> setDue(Todo todo, String? due) async {
    if (todo.parsed.done) return EditResult.ignored;
    return _editTodo(todo, (line) => line.withDue(due), done: false);
  }

  /// Links an open todo to the event named [to] instead of the one named [from].
  /// Either may be null, for none.
  Future<EditResult> setEvent(Todo todo, {String? from, String? to}) async {
    if (todo.parsed.done) return EditResult.ignored;
    final hidden = eventIndex.hidden(todo);
    return _editTodo(
      todo,
      (line) => line.withEvent(from: from, to: to, hidden: hidden),
      done: false,
    );
  }

  /// Sets, changes or removes the reminder of an open todo or an event.
  Future<EditResult> setReminder(Item item, Reminder? reminder) async {
    switch (item) {
      case Todo():
        if (item.parsed.done) return EditResult.ignored;
        return _editTodo(
          item,
          (line) => line.withReminder(reminder),
          done: false,
        );
      case Event():
        return _edit(item, (note) => note.events, (note, target) {
          final line = target.parsed.withReminder(reminder);
          if (line == null) return (null, EditResult.unsafe);
          return _ifRestStays(
            note,
            target,
            note.replaceLine(target.line, line),
            line,
          );
        });
      case Memo():
        return EditResult.ignored;
    }
  }

  /// Changes a todo's line. [change] gives null if it can't be done. The result
  /// must still be a todo, ticked or not as [done] says.
  Future<EditResult> _editTodo(
    Todo todo,
    String? Function(TodoLine line) change, {
    required bool done,
  }) async {
    if (todo.parsed.repeats) return EditResult.repeats;
    String? changed;
    final result = await _edit(
      todo,
      (note) => note.todos,
      (note, target) {
        changed = change(target.parsed);
        final line = changed;
        if (line == null || TodoLine.tryParse(line)?.done != done) {
          return (null, EditResult.unsafe);
        }
        return (note.replaceLine(target.line, line), null);
      },
      // The tapped one may have been ticked elsewhere and this one added since.
      unclear: (note) => note.todos.any(
        (t) =>
            t.parsed.done != todo.parsed.done &&
            t.parsed.asOpen == todo.parsed.asOpen,
      ),
    );
    if (result == EditResult.saved) {
      tickedHere.remove((todo.path, todo.raw));
      if (done) tickedHere.add((todo.path, changed!));
    }
    return result;
  }

  /// Changes an event where it is, even if its month is now another one.
  Future<EditResult> changeEvent(Event event, String text, When when) =>
      _edit(event, (note) => note.events, (note, target) {
        final line = target.parsed.changed(
          text: newText(target, text),
          when: when,
        );
        if (line == null) return (null, EditResult.unsafe);
        return _ifRestStays(
          note,
          target,
          note.replaceLine(target.line, line),
          line,
        );
      });

  /// The text [event] gets when [text] is typed: its own if only the spacing
  /// differs, as in a form that shows it on one line.
  static String newText(Event event, String text) {
    final typed = oneLine(text), own = event.parsed.text;
    return typed == oneLine(own) ? own : typed;
  }

  /// Gives an event a link called [name], for its todos to share. Not if it has
  /// links already: other events share those.
  Future<EditResult> nameEvent(Event event, String name) async =>
      event.parsed.names.isEmpty
      ? changeEvent(event, withName(event.parsed.text, name), event.parsed.when)
      : EditResult.unsafe;

  /// Removes an event's line, unless other lines belong to it.
  Future<EditResult> deleteEvent(Event event) =>
      _edit(event, (note) => note.events, (note, target) {
        final after = note.removeLine(target.line);
        if (after == null) return (null, EditResult.hasLinesBelow);
        return _ifRestStays(note, target, after, null);
      });

  /// [after], if it reads as [note] does apart from [target], which is now
  /// [line] or gone. A line can start a code block, and so hide what follows.
  static (Uint8List?, EditResult?) _ifRestStays(
    Note note,
    Event target,
    Uint8List after,
    String? line,
  ) {
    String all(Iterable<String> todos, Iterable<String> events) =>
        [...todos, '', ...events].join('\n');
    final now = Note.parse(note.path, after);
    final wanted = all(note.todos.map((t) => t.raw), [
      for (final e in note.events)
        if (!identical(e, target)) e.raw else ?line,
    ]);
    final found = all(
      now.todos.map((t) => t.raw),
      now.events.map((e) => e.raw),
    );
    final same = found == wanted && now.memos.length == note.memos.length;
    return same ? (after, null) : (null, EditResult.unsafe);
  }

  /// Makes [memo] say [text], leaving the lines that stay the same alone.
  Future<EditResult> changeMemo(Memo memo, String text) =>
      _edit(memo, (note) => note.memos, (note, target) {
        final edit = target.parsed.changed(text);
        if (edit == null) return (null, EditResult.notOneMemo);
        final after = note.replaceLines(
          target.line + edit.from,
          edit.count,
          edit.lines,
        );
        return _ifMemosStay(note, target, after, text);
      });

  /// Removes a memo with all its lines.
  Future<EditResult> deleteMemo(Memo memo) =>
      _edit(memo, (note) => note.memos, (note, target) {
        final after = note.replaceLines(
          target.line,
          target.parsed.raw.length,
          const [],
        );
        return _ifMemosStay(note, target, after, null);
      });

  /// [after], if everything in it reads as in [note] apart from [target], which
  /// now says [text] or is gone.
  static (Uint8List?, EditResult?) _ifMemosStay(
    Note note,
    Memo target,
    Uint8List after,
    String? text,
  ) {
    final now = Note.parse(note.path, after);
    final at = note.memos.indexOf(target);
    final before = [for (final m in note.memos) m.raw]..removeAt(at);
    final found = [for (final m in now.memos) m.raw];
    var fine = true;
    if (text != null) {
      fine =
          found.length > at &&
          MemoLines.tidy(now.memos[at].text)?.trimLeft() ==
              MemoLines.tidy(text)?.trimLeft();
      if (fine) found.removeAt(at);
    }
    fine = fine && _same(before, found) && _sameOthers(note, now);
    if (fine) return (after, null);
    return (null, text == null ? EditResult.unsafe : EditResult.notOneMemo);
  }

  static bool _same(List<String> a, List<String> b) =>
      a.length == b.length &&
      [for (final (i, s) in a.indexed) s == b[i]].every((same) => same);

  /// Whether both have the same todos and events.
  static bool _sameOthers(Note a, Note b) =>
      _same(
        [for (final t in a.todos) t.raw],
        [for (final t in b.todos) t.raw],
      ) &&
      _same(
        [for (final e in a.events) e.raw],
        [for (final e in b.events) e.raw],
      );

  /// Changes one line of a note: finds [item] again among [items], and saves
  /// what [change] makes of the note. [unclear] tells whether, in a note that
  /// has changed, even a single match may be another one.
  Future<EditResult> _edit<T extends Item>(
    T item,
    List<T> Function(Note note) items,
    (Uint8List?, EditResult?) Function(Note note, T target) change, {
    bool Function(Note note)? unclear,
  }) async {
    final key = (item.path, item.line);
    if (!_busy.add(key)) return EditResult.ignored;
    try {
      return await _inTurn(() async {
        if (_damaged.contains(item.path)) return EditResult.notRestored;
        final (before, note, problem) = await _read(item.path);
        if (problem != null) return problem;

        final matches = items(note!).where((t) => t.raw == item.raw).toList();
        if (matches.isEmpty) return EditResult.lineChanged;
        // With identical lines, now or when the user saw them, a line number
        // only means something if the note is exactly as it was. Even a single
        // match may be the other one, if the tapped one was changed elsewhere.
        final same = note.hash == item.noteHash;
        if (!same &&
            (item.hasTwin ||
                matches.length > 1 ||
                (unclear?.call(note) ?? false))) {
          return EditResult.ambiguous;
        }
        final target = same
            ? matches.firstWhere((t) => t.line == item.line)
            : matches.single;

        final (after, refused) = change(note, target);
        if (after == null) return refused!;
        if (sameBytes(after, before!)) return EditResult.ignored;
        return _save(item.path, before, after);
      });
    } finally {
      _busy.remove(key);
    }
  }

  /// One line, whatever was typed or pasted.
  static String oneLine(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Adds an open todo at the end of [todoFile], making the file if needed.
  /// [event] is the name of the event it belongs to.
  Future<EditResult> add(String text, {String? due, String? event}) async {
    var line = '- [ ] ${oneLine(text)}';
    if (event != null) line = TodoLine.tryParse(line)!.withLink(event);
    if (due != null) {
      final dated = TodoLine.tryParse(line)!.withDue(due);
      if (dated == null) return EditResult.unsafe;
      line = dated;
    }
    return _append(todoFile, [line], (note) => note.todos);
  }

  /// Adds an event at the end of its month's [eventFile].
  Future<EditResult> addEvent(String text, When when) async {
    final line = EventLine.make(oneLine(text), when);
    if (line == null) return EditResult.unsafe;
    return _append(eventFile(when.date), [line], (note) => note.events);
  }

  /// Adds a memo of any length at the end of [memoFile].
  Future<EditResult> addMemo(String text) async {
    final lines = MemoLines.make(text);
    if (lines == null) return EditResult.notOneMemo;
    return _append(memoFile, lines, (note) => note.memos);
  }

  /// The note at [wanted] as the vault spells it. Android ignores capitals, so
  /// `Events` and `events` are one folder.
  String _spelled(String wanted, Iterable<String> paths) {
    final small = wanted.toLowerCase();
    final folder = small.substring(0, small.lastIndexOf('/') + 1);
    var found = wanted;
    for (final path in paths) {
      if (path == wanted) return path;
      final other = path.toLowerCase();
      if (other == small) {
        found = path;
      } else if (found == wanted && other.startsWith(folder)) {
        found =
            path.substring(0, folder.length) + wanted.substring(folder.length);
      }
    }
    return found;
  }

  /// Adds [lines] at the end of a note, where they must be the last of [items].
  Future<EditResult> _append(
    String wanted,
    List<String> lines,
    List<Item> Function(Note note) items,
  ) => _inTurn(() async {
    var path = _spelled(wanted, paths);
    if (_damaged.contains(path)) return EditResult.notRestored;
    var (before, note, problem) = await _read(path);
    if (problem == EditResult.noteMissing) {
      try {
        await _files.create(path);
        // It may be in a folder without notes, with other capitals.
        path = _spelled(path, [for (final s in await _files.list()) s.path]);
      } on VaultLost {
        rethrow;
      } catch (_) {
        return EditResult.writeFailed;
      }
      (before, note, problem) = await _read(path);
    }
    if (problem != null) return problem;

    final raw = lines.join('\n');
    final after = note!.appendLines(lines), then = Note.parse(path, after);
    bool counts(Note n, String raw) {
      final last = items(n).lastOrNull;
      return last?.raw == raw && last!.line >= note!.lineCount - 1;
    }

    if (items(note) is List<Memo>) {
      final plain = Note.parse(path, note.appendLines(const ['- a']));
      if (!counts(plain, '- a')) return EditResult.endsInCode;
      final fine =
          counts(then, raw) &&
          then.memos.length == note.memos.length + 1 &&
          _sameOthers(note, then);
      if (!fine) return EditResult.notOneMemo;
    } else if (!counts(then, raw)) {
      return EditResult.endsInCode;
    }
    final result = await _save(path, before!, after);
    if (result != EditResult.changedMeanwhile) return result;
    // Another app wrote straight after. Often the new line is still there.
    final (_, now, _) = await _read(path);
    int copies(Note n) => items(n).where((t) => t.raw == raw).length;
    if (now == null || copies(now) <= copies(note)) return result;
    _keep(path, null, now);
    return EditResult.saved;
  });

  Future<(Uint8List?, Note?, EditResult?)> _read(String path) async {
    try {
      final bytes = await _files.read(path);
      return (bytes, Note.parse(path, bytes), null);
    } on VaultLost {
      rethrow;
    } on NoteMissing {
      return (null, null, EditResult.noteMissing);
    } on NotUtf8 {
      return (null, null, EditResult.notUtf8);
    } catch (_) {
      return (null, null, EditResult.readFailed);
    }
  }

  /// Backs up, writes and checks. The only way a note's content changes, apart
  /// from putting an original back.
  Future<EditResult> _save(
    String path,
    Uint8List before,
    Uint8List after,
  ) async {
    final PendingWrite write;
    try {
      write = await _backups.begin(_files.id, path, before, after, _now());
    } catch (_) {
      return EditResult.backupFailed;
    }

    try {
      // Checks once more that the note is still [before].
      await _files.write(path, after, expected: before);
    } on NoteChanged {
      await _settle(write);
      return EditResult.lineChanged;
    } catch (_) {
      // What matters is what is in the note now, checked next.
    }
    return _check(write);
  }

  Future<EditResult> _check(PendingWrite write) async {
    try {
      final found = await _files.read(write.path);
      if (sameBytes(found, write.after)) {
        // No stat, so the next refresh reads this note again.
        _keep(write.path, null, Note.parse(write.path, found));
        await _settle(write);
        return EditResult.saved;
      }
      if (sameBytes(found, write.before)) {
        await _settle(write);
        return EditResult.writeFailed;
      }
      if (!isInterruptedWrite(found, write.before, write.after)) {
        await _settle(write);
        return EditResult.changedMeanwhile;
      }
      await _files.write(write.path, write.before, expected: found);
      if (sameBytes(await _files.read(write.path), write.before)) {
        await _settle(write);
        return EditResult.restored;
      }
    } catch (_) {
      // Still unfinished, so the next refresh or start tries again.
    }
    _damaged.add(write.path);
    return EditResult.notRestored;
  }

  /// Deals with writes that were cut off when the app was last closed.
  /// Call before the first [scan].
  Future<List<(String, Recovery)>> recover() => _inTurn(_recover);

  Future<List<(String, Recovery)>> _recover() async {
    final (writes, bad) = await _backups.unfinished();
    final results = [for (var i = 0; i < bad; i++) ('', Recovery.badRecord)];
    // Notes that still can't be repaired are added again below.
    _damaged.clear();
    for (final write in writes) {
      if (write.handled.contains(_files.id)) {
        if (_tooOld(write)) await _settle(write);
        continue;
      }
      // After a rename the same vault has a new id, and a copy has its own, so
      // repair wherever the content matches. Once the original folder is fine,
      // or a folder was seen whole, stop: a later tick by hand there could look
      // like an unfinished write and be undone.
      final here = write.vault == _files.id;
      try {
        final found = await _files.read(write.path);
        final whole =
            sameBytes(found, write.before) || sameBytes(found, write.after);
        if (whole) {
          await (here ? _settle(write) : _handled(write));
        } else if (isInterruptedWrite(found, write.before, write.after)) {
          await _files.write(write.path, write.before, expected: found);
          final ok = sameBytes(await _files.read(write.path), write.before);
          if (ok) {
            // The vault may have been copied while the note was damaged.
            await _handled(write);
          } else {
            _damaged.add(write.path);
          }
          results.add((write.path, ok ? Recovery.repaired : Recovery.failed));
        } else {
          final known = !here && write.handled.isNotEmpty;
          await (here ? _settle(write) : _handled(write));
          // Once it is dealt with, a different note elsewhere is no news.
          if (!known) results.add((write.path, Recovery.changedSince));
        }
      } on VaultLost {
        rethrow;
      } on NoteMissing {
        // Perhaps the wrong folder was picked, so keep trying for a week.
        if (_tooOld(write)) await _settle(write);
        if (here || write.handled.isEmpty) {
          results.add((write.path, Recovery.missing));
        }
      } catch (_) {
        _damaged.add(write.path);
        results.add((write.path, Recovery.failed));
      }
    }
    return results;
  }

  Future<void> _handled(PendingWrite write) async {
    if (_tooOld(write)) return _settle(write);
    try {
      await _backups.handledIn(write, _files.id);
    } catch (_) {
      // As in [_settle]: the note itself is fine.
    }
  }

  bool _tooOld(PendingWrite write) =>
      _now().difference(write.started).inDays >= 7;

  /// The note is already right, so failing to tidy up must not look like a
  /// failed write. Leftovers are dealt with by [recover].
  Future<void> _settle(PendingWrite write) async {
    try {
      await _backups.finish(write);
    } catch (_) {}
  }

  Future<T> _inTurn<T>(Future<T> Function() action) {
    final result = _last.then((_) => action());
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }
}
