import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:handle/core/backups.dart';
import 'package:handle/core/todo_line.dart';
import 'package:handle/core/vault.dart';
import 'package:handle/core/vault_files.dart';

import '../tool/dir_files.dart';
import 'fake_files.dart';

const today = '2026-12-29';

void main() {
  late Directory tmp;
  late FakeFiles files;
  late Vault vault;
  var now = DateTime(2026, 12, 29, 23, 59);

  Vault open() => Vault(files, Backups(tmp), now: () => now);
  setUp(() {
    now = DateTime(2026, 12, 29, 23, 59);
    tmp = Directory.systemTemp.createTempSync('handle-test');
    files = FakeFiles();
    vault = open();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  List<String> kept(String ext) => [
    for (final f in tmp.listSync())
      if (f.path.endsWith('.$ext')) f.path,
  ];

  /// Ticks the todo at [index] of a note, checks the result, then unticks it.
  Future<void> roundTrip(String before, String after, {int index = 0}) async {
    files.put('a.md', before);
    await vault.scan();
    expect(await vault.setDone(vault.todos[index], true), EditResult.saved);
    expect(files.notes['a.md'], utf8.encode(after));
    expect(await vault.setDone(vault.todos[index], false), EditResult.saved);
    expect(files.notes['a.md'], utf8.encode(before));
  }

  group('only the line changes', () {
    test(
      'plain',
      () => roundTrip(
        '# T\n- [ ] Call broker 📅 $today\nend\n',
        '# T\n- [x] Call broker 📅 $today ✅ $today\nend\n',
      ),
    );
    test(
      'Windows, old Mac and mixed line endings',
      () => roundTrip(
        'a\r\n- [ ] b\r\nc\rd\n\r\n',
        'a\r\n- [x] b ✅ $today\r\nc\rd\n\r\n',
      ),
    );
    test('no final newline', () => roundTrip('- [ ] b', '- [x] b ✅ $today'));
    test(
      'byte order mark',
      () => roundTrip('\uFEFF- [ ] b\n', '\uFEFF- [x] b ✅ $today\n'),
    );
    test(
      'spaces at the end',
      () => roundTrip('- [ ] b  \t\nc  \n', '- [x] b ✅ $today  \t\nc  \n'),
    );
    test(
      'before a block ID',
      () => roundTrip(
        '- [ ] b 📅 $today ^abc123\n- [ ] c  ^x-1  \n',
        '- [x] b 📅 $today ✅ $today ^abc123\n- [ ] c  ^x-1  \n',
      ),
    );
    test(
      'block ID with odd spaces',
      () => roundTrip('- [ ] c  ^x-1  \n', '- [x] c ✅ $today  ^x-1  \n'),
    );
    test('only a block ID', () => roundTrip('- [ ] ^x', '- [x] ✅ $today ^x'));
    test('no text', () => roundTrip('- [ ] \n', '- [x] ✅ $today \n'));
    test(
      'an old done date is kept',
      () => roundTrip(
        '- [ ] b ✅ 2026-01-01\n',
        '- [x] b ✅ 2026-01-01 ✅ $today\n',
      ),
    );
    test(
      'Korean, Chinese, unusual characters',
      () => roundTrip(
        '한\u2028글\u0085\n\t1) [ ] 准备 👩‍👩‍👧 e\u0301\u00A0x\n\u0000\n',
        '한\u2028글\u0085\n\t1) [x] 准备 👩‍👩‍👧 e\u0301\u00A0x ✅ $today\n\u0000\n',
      ),
    );
    test('unticking a todo done elsewhere', () async {
      files.put('a.md', '- [X] a ✅ 2026-01-01 ^id\n- [x] b\n');
      await vault.scan();
      await vault.setDone(vault.todos[0], false);
      await vault.setDone(vault.todos[1], false);
      expect(files.text('a.md'), '- [ ] a ^id\n- [ ] b\n');
    });
    test('unticking when something follows the done date', () {
      for (final (done, open) in [
        ('- [x] a ✅ 2026-01-01 #tag', '- [ ] a #tag'),
        ('- [x] a ✅2026-01-01', '- [ ] a'),
        ('- [x] a ✅ 2026-01-01 📅 $today ^x', '- [ ] a 📅 $today ^x'),
        ('- [x] a ✅ 2026-01-01 later', '- [ ] a ✅ 2026-01-01 later'),
      ]) {
        expect(TodoLine.tryParse(done)!.untick(), open);
      }
    });
  });

  test("the done date is the phone's local date", () async {
    now = DateTime(2027, 1, 1, 0, 1);
    await roundTrip('- [ ] a', '- [x] a ✅ 2027-01-01');
  });

  group('finding the line', () {
    Future<EditResult> tickAfter(
      String seen,
      String current, [
      int i = 0,
    ]) async {
      files.put('a.md', seen);
      await vault.scan();
      final todo = vault.todos[i];
      files.put('a.md', current);
      return vault.setDone(todo, true);
    }

    Future<void> refuses(
      String seen,
      String current,
      EditResult why, [
      int i = 0,
    ]) async {
      expect(await tickAfter(seen, current, i), why);
      expect(files.text('a.md'), current);
      expect(files.writes, 0);
    }

    test('moved but unique', () async {
      expect(
        await tickAfter('- [ ] a\n', 'new\n\n- [ ] a\n'),
        EditResult.saved,
      );
      expect(files.text('a.md'), 'new\n\n- [x] a ✅ $today\n');
    });
    test(
      'changed',
      () => refuses('- [ ] a\n', '- [ ] a!\n', EditResult.lineChanged),
    );
    test(
      'only spaces changed',
      () => refuses('- [ ] a\n', '- [ ] a \n', EditResult.lineChanged),
    );
    test('deleted', () => refuses('- [ ] a\n', 'x\n', EditResult.lineChanged));
    test(
      'already ticked',
      () => refuses('- [ ] a\n', '- [x] a\n', EditResult.lineChanged),
    );
    test(
      'now inside a code block',
      () => refuses('- [ ] a\n', '```\n- [ ] a\n```\n', EditResult.lineChanged),
    );
    test(
      'a copy was added',
      () => refuses('- [ ] a\n', '- [ ] a\n- [ ] a\n', EditResult.ambiguous),
    );
    // The first copy now sits where the second one was.
    test(
      'identical lines shifted',
      () => refuses(
        '- [ ] a\n- [ ] a\n',
        'new\n- [ ] a\n- [ ] a\n',
        EditResult.ambiguous,
        1,
      ),
    );
    test(
      'identical lines in an unchanged note',
      () => roundTrip(
        '- [ ] a\n- [ ] a\n- [ ] a\n',
        '- [ ] a\n- [x] a ✅ $today\n- [ ] a\n',
        index: 1,
      ),
    );
    for (final (what, current) in [
      ('ticked elsewhere', '- [ ] a\n# B\n- [x] a\n'),
      ('deleted elsewhere', '- [ ] a\n# B\n'),
    ]) {
      test('one of two identical lines was $what', () async {
        await refuses(
          '- [ ] a\n# B\n- [ ] a\n',
          current,
          EditResult.ambiguous,
          1,
        );
      });
    }
    test(
      'ticked elsewhere, and an identical one added',
      () => refuses(
        '# Mon\n- [ ] gym\n',
        '# Mon\n- [x] gym ✅ $today\n# Tue\n- [ ] gym\n',
        EditResult.ambiguous,
      ),
    );
    test('an old ticked twin does not matter if nothing changed', () async {
      const note = '- [x] gym ✅ 2026-12-22\n- [ ] gym\n';
      expect(await tickAfter(note, note, 1), EditResult.saved);
    });
    test('deleted note is not created again', () async {
      files.put('a.md', '- [ ] a');
      await vault.scan();
      files.notes.clear();
      expect(await vault.setDone(vault.todos[0], true), EditResult.noteMissing);
      expect(files.notes, isEmpty);
    });
    test('changed while the backup was being saved', () async {
      files.put('a.md', '- [ ] a');
      await vault.scan();
      files.beforeWrite = () => files.put('a.md', '- [ ] a\nedit');
      expect(await vault.setDone(vault.todos[0], true), EditResult.lineChanged);
      expect(files.text('a.md'), '- [ ] a\nedit');
      expect(files.writes, 0);
      expect(kept('json'), isEmpty);
    });
  });

  test('refuses notes that are not valid UTF-8', () async {
    for (final bad in [
      [0xFF],
      [0xC0, 0xAF],
      [0xED, 0xA0, 0x80],
      [0xE2, 0x9C],
    ]) {
      files.put('a.md', '- [ ] a\n');
      await vault.scan();
      final bytes = [...utf8.encode('- [ ] a\n'), ...bad];
      files.put('a.md', bytes);
      expect(await vault.setDone(vault.todos[0], true), EditResult.notUtf8);
      expect(files.notes['a.md'], bytes);
    }
    // Decoding would silently drop the second of two byte order marks.
    files.put('a.md', '\uFEFF\uFEFF- [ ] a\n');
    expect((await vault.scan()).unreadable, ['a.md']);
  });

  test('refuses a change that would leave no todo', () async {
    // U+0085 looks like a space, but not one that may follow a checkbox.
    const note = '- [x] ✅ 2026-12-29\u0085⏫\n';
    files.put('a.md', note);
    await vault.scan();
    expect(await vault.setDone(vault.todos.single, false), EditResult.unsafe);
    expect(files.text('a.md'), note);
    expect(files.writes, 0);
  });

  test('repeating todos are listed but not ticked', () async {
    files.put('a.md', '- [ ] a 🔁 every week 📅 $today\n- [x] b 🔁 매주\n');
    await vault.scan();
    expect(vault.todos.length, 2);
    expect(await vault.setDone(vault.todos[0], true), EditResult.repeats);
    expect(await vault.setDone(vault.todos[1], false), EditResult.repeats);
    expect(files.writes, 0);
  });

  group('at the same time', () {
    test('two quick taps edit once', () async {
      files.put('a.md', '- [ ] a');
      await vault.scan();
      final todo = vault.todos[0];
      final r = await Future.wait([
        vault.setDone(todo, true),
        vault.setDone(todo, true),
      ]);
      expect(r, [EditResult.saved, EditResult.ignored]);
      expect(files.text('a.md'), '- [x] a ✅ $today');
      // A late tap that still holds the old line changes nothing either.
      expect(await vault.setDone(todo, true), EditResult.lineChanged);
      expect(files.writes, 1);
    });
    test('two todos in one note both save', () async {
      files.put('a.md', '- [ ] a\n- [ ] b\n');
      await vault.scan();
      final r = await Future.wait([
        for (final t in vault.todos) vault.setDone(t, true),
      ]);
      expect(r, [EditResult.saved, EditResult.saved]);
      expect(files.text('a.md'), '- [x] a ✅ $today\n- [x] b ✅ $today\n');
    });
    test('a tick during a refresh', () async {
      files.put('a.md', '- [ ] a\n');
      await vault.scan();
      final todo = vault.todos[0];
      files.put('a.md', 'new\n- [ ] a\n');
      final scan = vault.scan();
      final tick = vault.setDone(todo, true);
      final scan2 = vault.scan();
      expect(await tick, EditResult.saved);
      await Future.wait([scan, scan2]);
      expect(files.text('a.md'), 'new\n- [x] a ✅ $today\n');
      expect(vault.todos.single.parsed.done, isTrue);
    });
  });

  group('when a write goes wrong', () {
    const before = '- [ ] a\nmore\n';
    setUp(() async {
      files.put('a.md', before);
      await vault.scan();
    });
    Future<EditResult> tick() => vault.setDone(vault.todos[0], true);

    test('the original is backed up before writing', () async {
      late List<int> backup;
      files.onWrite = (path, bytes) {
        backup = File(kept('old').single).readAsBytesSync();
        files.put(path, bytes);
      };
      expect(await tick(), EditResult.saved);
      expect(backup, utf8.encode(before));
      expect(kept('old').length, 1);
      expect(kept('json') + kept('new'), isEmpty);
    });
    test('nothing written', () async {
      files.onWrite = (_, _) => throw const FileSystemException('disk full');
      expect(await tick(), EditResult.writeFailed);
      expect(files.text('a.md'), before);
    });
    test('success claimed but nothing written', () async {
      files.onWrite = (_, _) {};
      expect(await tick(), EditResult.writeFailed);
    });
    test('part written, then restored', () async {
      files.onWrite = (path, bytes) {
        files.put(path, [...bytes.take(5), ...utf8.encode(before).skip(5)]);
        throw const FileSystemException('disk full');
      };
      expect(await tick(), EditResult.restored);
      expect(files.text('a.md'), before);
    });
    test("another app's edit is left alone, with a backup kept", () async {
      files.onWrite = (path, _) => files.put(path, 'their edit');
      expect(await tick(), EditResult.changedMeanwhile);
      expect(files.text('a.md'), 'their edit');
      expect(File(kept('old').single).readAsStringSync(), before);
      expect(await open().recover(), isEmpty);
    });
    test('a damaged note is not edited until it is repaired', () async {
      files.onWrite = (path, bytes) {
        files.put(path, bytes.take(bytes.length - 2).toList());
        files.onWrite = (_, _) => throw const FileSystemException('disk full');
      };
      expect(await tick(), EditResult.notRestored);
      final damaged = files.text('a.md');
      expect(await tick(), EditResult.notRestored);
      expect(files.text('a.md'), damaged);
      // Still can't be repaired, so still not edited.
      files.onWrite = (_, _) => throw const FileSystemException('disk full');
      expect((await vault.scan()).repairs, [('a.md', Recovery.failed)]);
      expect(
        await vault.setDone(vault.todos[0], false),
        EditResult.notRestored,
      );
      expect(files.text('a.md'), damaged);
      expect((await vault.scan()).repairs, [('a.md', Recovery.repaired)]);
      expect(files.text('a.md'), before);
      expect((await vault.scan()).repairs, isEmpty);
      expect(await tick(), EditResult.saved);
    });
    test('a refresh allows changes again if the note was fine', () async {
      files.onWrite = (path, bytes) {
        files.put(path, bytes);
        files.beforeRead[files.reads.length + 1] = () =>
            throw const FileSystemException('busy');
      };
      expect(await tick(), EditResult.notRestored);
      expect((await vault.scan()).repairs, isEmpty);
      expect(await vault.setDone(vault.todos[0], false), EditResult.saved);
    });
    test('restore fails too, then the next start repairs it', () async {
      files.onWrite = (path, bytes) {
        files.put(path, bytes.take(bytes.length - 2).toList());
        files.onWrite = (_, _) => throw const FileSystemException('disk full');
      };
      expect(await tick(), EditResult.notRestored);
      expect(await open().recover(), [('a.md', Recovery.repaired)]);
      expect(files.text('a.md'), before);
    });
    test('note deleted midway', () async {
      files.onWrite = (path, _) {
        files.notes.remove(path);
        throw NoteMissing(path);
      };
      expect(await tick(), EditResult.notRestored);
      expect(files.notes, isEmpty);
      expect(File(kept('old').single).readAsStringSync(), before);
    });
    test('no backup, no write', () async {
      final blocked = File('${tmp.path}/file')..createSync();
      vault = Vault(files, Backups(Directory(blocked.path)), now: () => now);
      await vault.scan();
      expect(await tick(), EditResult.backupFailed);
      expect(files.writes, 0);
    });
    test('folder lost', () async {
      final todo = vault.todos[0];
      files.lost = true;
      await expectLater(vault.setDone(todo, true), throwsA(isA<VaultLost>()));
      files.lost = false;
      expect(files.text('a.md'), before);
    });
  });

  group('closed during a write', () {
    /// Leaves the disk as it is when the app dies with [found] in the note.
    Future<void> die(String before, String after, List<int> found) async {
      for (final f in tmp.listSync()) {
        f.deleteSync();
      }
      await Backups(tmp)
          .begin('vault', 'a.md', utf8.encode(before), utf8.encode(after), now);
      files.put('a.md', found);
    }

    for (final (name, before, after) in [
      ('tick', '- [ ] 가\nmore 📅\n', '- [x] 가 ✅ $today\nmore 📅\n'),
      ('untick', '- [x] 가 ✅ $today\nmore 📅\n', '- [ ] 가\nmore 📅\n'),
      ('tick on the last line', 'x\n- [ ] 가', 'x\n- [x] 가 ✅ $today'),
    ]) {
      test('$name, stopped at every byte', () async {
        final b = utf8.encode(before), a = utf8.encode(after);
        for (var k = 0; k <= a.length; k++) {
          await die(before, after, [...a.take(k), ...b.skip(k)]);
          final report = await open().recover();
          final whole = files.text('a.md');
          expect(whole == before || whole == after, isTrue, reason: 'byte $k');
          for (final r in report) {
            expect(r, ('a.md', Recovery.repaired));
          }
          expect(await open().recover(), isEmpty);
        }
      });
      test('$name, and the repair stopped at every byte', () async {
        final b = utf8.encode(before), a = utf8.encode(after);
        for (var k = 0; k <= a.length; k++) {
          final half = [...a.take(k), ...b.skip(k)];
          for (var m = 0; m <= b.length; m++) {
            await die(before, after, [...b.take(m), ...half.skip(m)]);
            await open().recover();
            final whole = files.text('a.md');
            expect(
              whole == before || whole == after,
              isTrue,
              reason: 'write stopped at $k, repair at $m',
            );
          }
        }
      });
    }

    const before = '- [ ] a\nmore\n', after = '- [x] a ✅ $today\nmore\n';
    test('changed since, so left alone', () async {
      for (final edit in [
        '- [x] a ✅ $today\nmore\nand more\n',
        '- [x] a\nmore!\n',
        // Emptied, or its last line deleted, on purpose.
        '',
        '- [x] a ',
      ]) {
        await die(before, after, utf8.encode(edit));
        expect(await open().recover(), [('a.md', Recovery.changedSince)]);
        expect(files.text('a.md'), edit);
        expect(kept('old').length, 1);
        expect(await open().recover(), isEmpty);
      }
    });
    test('wrong folder picked first', () async {
      final half = [
        ...utf8.encode(after).take(10),
        ...utf8.encode(before).skip(10),
      ];
      await die(before, after, half);
      files.notes.clear();
      expect(await open().recover(), [('a.md', Recovery.missing)]);
      files.put('a.md', half);
      expect(await open().recover(), [('a.md', Recovery.repaired)]);
      expect(files.text('a.md'), before);
    });
    test('another vault with the same note opened first', () async {
      final half = [
        ...utf8.encode(after).take(10),
        ...utf8.encode(before).skip(10),
      ];
      for (final other in [before, after, 'unrelated']) {
        await die(before, after, utf8.encode(other));
        files.id = 'other';
        await open().recover();
        expect(files.text('a.md'), other);
        files.id = 'vault';
        files.put('a.md', half);
        expect(await open().recover(), [('a.md', Recovery.repaired)]);
        expect(files.text('a.md'), before);
      }
    });
    test('repaired after the vault was renamed', () async {
      await die(before, after, [
        ...utf8.encode(after).take(10),
        ...utf8.encode(before).skip(10),
      ]);
      files.id = 'renamed';
      expect(await open().recover(), [('a.md', Recovery.repaired)]);
    });
    test('a damaged record does not block the others', () async {
      await die(before, after, [
        ...utf8.encode(after).take(10),
        ...utf8.encode(before).skip(10),
      ]);
      File('${tmp.path}/0.json').writeAsStringSync('{');
      expect(await open().recover(), [
        ('', Recovery.badRecord),
        ('a.md', Recovery.repaired),
      ]);
      // Reported once only.
      expect(await open().recover(), isEmpty);
    });
    test('a copy opened first does not use up the repair', () async {
      final half = [
        ...utf8.encode(after).take(10),
        ...utf8.encode(before).skip(10),
      ];
      await die(before, after, half);
      for (final folder in ['copy', 'vault', 'copy 2']) {
        files.id = folder;
        files.put('a.md', half);
        expect(await open().recover(), [('a.md', Recovery.repaired)]);
        expect(files.text('a.md'), before);
        // Later changes there are the user's, even if they look like ours.
        files.put('a.md', half);
        expect(await open().recover(), isEmpty);
        expect(files.notes['a.md'], half);
      }
      now = now.add(const Duration(days: 8));
      await open().recover();
      expect(kept('json'), isEmpty);
      expect(kept('old').length, 1);
    });
    test('a tick by hand in another vault is not undone', () async {
      const byHand = '- [x] a\nmore\n';
      // Whether the original folder is opened again first, or not.
      for (final reopened in [true, false]) {
        files.id = 'vault';
        await die(before, after, utf8.encode(after));
        if (reopened) await open().recover();
        files.id = 'real';
        files.put('a.md', before);
        expect(await open().recover(), isEmpty);
        files.put('a.md', byHand);
        expect(await open().recover(), isEmpty);
        expect(files.text('a.md'), byHand);
      }
    });
    test('the record is closed once the original folder is fine', () async {
      for (final whole in [before, after]) {
        await die(before, after, utf8.encode(whole));
        await open().recover();
        expect(kept('json'), isEmpty);
      }
    });
    test('a missing original is reported after another folder', () async {
      await die(before, after, utf8.encode('different'));
      files.id = 'other';
      await open().recover();
      files.id = 'vault';
      files.notes.clear();
      expect(await open().recover(), [('a.md', Recovery.missing)]);
    });
    test('the original folder is still checked after another one', () async {
      await die(before, after, utf8.encode('different'));
      files.id = 'other';
      expect(await open().recover(), [('a.md', Recovery.changedSince)]);
      files.id = 'vault';
      expect(await open().recover(), [('a.md', Recovery.changedSince)]);
      expect(await open().recover(), isEmpty);
    });
    test('no warning in another vault once it was repaired', () async {
      await die(before, after, [
        ...utf8.encode(after).take(10),
        ...utf8.encode(before).skip(10),
      ]);
      expect(await open().recover(), [('a.md', Recovery.repaired)]);
      files.id = 'other';
      files.notes.clear();
      expect(await open().recover(), isEmpty);
      files.put('a.md', 'another note');
      expect(await open().recover(), isEmpty);
    });
    test('the repair compares with what it checked', () async {
      await die(before, after, [
        ...utf8.encode(after).take(10),
        ...utf8.encode(before).skip(10),
      ]);
      // Whatever is there at a second read was not checked, so it stays.
      files.beforeRead[files.reads.length + 2] = () =>
          files.put('a.md', 'theirs');
      await open().recover();
      expect(files.text('a.md'), 'theirs');
    });
    test('a changed note in a renamed folder is reported once', () async {
      await die(before, after, utf8.encode('edited'));
      files.id = 'renamed';
      expect(await open().recover(), [('a.md', Recovery.changedSince)]);
      expect(await open().recover(), isEmpty);
    });
    test('gives up on a missing note after a week', () async {
      await die(before, after, utf8.encode(before));
      files.notes.clear();
      now = now.add(const Duration(days: 8));
      expect((await open().recover()).length, 1);
      expect(await open().recover(), isEmpty);
    });
    test('a half-saved backup is ignored', () async {
      files.put('a.md', before);
      File('${tmp.path}/1.old').writeAsStringSync('- [');
      File('${tmp.path}/1.tmp').writeAsStringSync('{"pa');
      expect(await open().recover(), isEmpty);
      expect(files.text('a.md'), before);
    });
  });

  test('a save compares with what the change was made from', () async {
    files.put('a.md', '- [ ] a');
    await vault.scan();
    files.beforeRead[files.reads.length + 2] = () =>
        files.put('a.md', 'theirs');
    await vault.setDone(vault.todos.single, true);
    expect(files.text('a.md'), 'theirs');
  });

  test('backups are flushed to storage before the note is written', () async {
    final flushed = <String>[];
    files.put('a.md', '- [ ] a');
    await IOOverrides.runZoned(() async {
      await vault.scan();
      files.beforeWrite = () => expect(flushed, ['old', 'new', 'tmp']);
      expect(await vault.setDone(vault.todos.single, true), EditResult.saved);
    }, createFile: (path) => _WatchedFile(path, flushed));
  });

  test('an unfinished write keeps its original, however old', () async {
    final backups = Backups(tmp, keep: 1);
    final a = utf8.encode('a'), b = utf8.encode('b');
    await backups.begin('vault', 'n.md', a, b, now);
    for (var i = 0; i < 3; i++) {
      await backups.finish(await backups.begin('vault', 'x.md', b, a, now));
    }
    final (writes, bad) = await backups.unfinished();
    expect(writes.single.before, a);
    expect(bad, 0);
  });

  test('the newest backup is kept if the clock was set back', () async {
    vault = Vault(files, Backups(tmp, keep: 3), now: () => now);
    files.put('a.md', '- [ ] a');
    await vault.scan();
    for (var i = 0; i < 6; i++) {
      final todo = vault.todos.single;
      await vault.setDone(todo, !todo.parsed.done);
    }
    now = now.subtract(const Duration(days: 1));
    files.put('a.md', '- [ ] precious');
    await vault.scan();
    await vault.setDone(vault.todos.single, true);
    final newest = (await Backups(tmp).recent()).first;
    expect(utf8.decode(await newest.read()), '- [ ] precious');
    expect(newest.time, now);
  });

  test('keeps only recent backups', () async {
    files.put('a.md', '- [ ] a');
    vault = Vault(files, Backups(tmp, keep: 3), now: () => now);
    await vault.scan();
    for (var i = 0; i < 8; i++) {
      final todo = vault.todos.single;
      expect(await vault.setDone(todo, !todo.parsed.done), EditResult.saved);
    }
    expect(kept('old').length, 3);
    expect(kept('info').length, 3);
    expect(tmp.listSync().length, 6);
  });

  test('backups name their note, newest first', () async {
    files.put('폴더/a.md', '- [ ] a');
    await vault.scan();
    await vault.setDone(vault.todos.single, true);
    now = now.add(const Duration(minutes: 1));
    await vault.setDone(vault.todos.single, false);
    final recent = await Backups(tmp).recent();
    expect([for (final b in recent) b.path], ['폴더/a.md', '폴더/a.md']);
    expect(utf8.decode(await recent.last.read()), '- [ ] a');
    expect(recent.first.time, now);
  });

  test('real files are overwritten in place, never created', () async {
    final dir = DirFiles(tmp);
    final f = File('${tmp.path}/a.md')..writeAsStringSync('long text');
    await dir.write(
      'a.md',
      Uint8List.fromList([65, 66]),
      expected: utf8.encode('long text'),
    );
    expect(f.readAsStringSync(), 'AB');
    await dir.write(
      'a.md',
      Uint8List.fromList([67, 68, 69]),
      expected: utf8.encode('AB'),
    );
    await expectLater(
      dir.write('a.md', Uint8List(1), expected: Uint8List(1)),
      throwsA(isA<NoteChanged>()),
    );
    await expectLater(dir.create('a.md'), throwsA(isA<NoteChanged>()));
    expect(f.readAsStringSync(), 'CDE');
    await expectLater(
      dir.write('b.md', Uint8List(1), expected: Uint8List(1)),
      throwsA(isA<NoteMissing>()),
    );
  });
}

/// A real file that notes which writes were flushed, by file ending.
class _WatchedFile implements File {
  _WatchedFile(this.path, this.flushed)
    : _real = Zone.root.run(() => File(path));
  @override
  final String path;
  final List<String> flushed;
  final File _real;

  void _note(bool flush) {
    if (flush) flushed.add(path.split('.').last);
  }

  @override
  Future<File> writeAsBytes(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) {
    _note(flush);
    return _real.writeAsBytes(bytes, mode: mode, flush: flush);
  }

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) {
    _note(flush);
    return _real.writeAsString(contents, mode: mode, flush: flush);
  }

  @override
  Future<bool> exists() => _real.exists();
  @override
  Future<File> rename(String to) => _real.rename(to);
  @override
  Future<FileSystemEntity> delete({bool recursive = false}) => _real.delete();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
