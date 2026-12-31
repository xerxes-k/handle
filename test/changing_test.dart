import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:handle/core/backups.dart';
import 'package:handle/core/note.dart';
import 'package:handle/core/sections.dart';
import 'package:handle/core/todo_line.dart';
import 'package:handle/core/vault.dart';
import 'package:handle/core/vault_files.dart';

import 'fake_files.dart';

const day = '2027-03-01';
const file = Vault.todoFile;

String? dated(String line, String? due) =>
    TodoLine.tryParse(line)!.withDue(due);

void main() {
  late Directory tmp;
  late FakeFiles files;
  late Vault vault;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('handle-test');
    files = FakeFiles();
    vault = Vault(files, Backups(tmp), now: () => DateTime(2026, 12, 30));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('the date in a line', () {
    test('is added at the end, before a block ID', () {
      expect(dated('- [ ] a', day), '- [ ] a 📅 $day');
      expect(dated('- [ ] a #t ⏫', day), '- [ ] a #t ⏫ 📅 $day');
      expect(dated('- [ ] a  ^x-1  ', day), '- [ ] a 📅 $day  ^x-1  ');
      expect(dated('- [ ] a [[n]]\t', day), '- [ ] a [[n]] 📅 $day\t');
    });
    test('is changed where it is', () {
      expect(
        dated('- [ ] a 📅 2026-01-01 #t ^x', day),
        '- [ ] a 📅 $day #t ^x',
      );
      expect(dated('- [ ] a 📆2026-01-01  ', day), '- [ ] a 📆$day  ');
      expect(dated('- [ ] a 📅 2026-02-30', day), '- [ ] a 📅 $day');
      // Tasks uses the first of two.
      expect(
        dated('- [ ] a 📅 2026-01-01 📅 2026-01-02', day),
        '- [ ] a 📅 $day 📅 2026-01-02',
      );
    });
    test('is removed, and nothing else', () {
      expect(dated('- [ ] a 📅 2026-01-01 #t ^x', null), '- [ ] a #t ^x');
      expect(dated('- [ ] a  📅 2026-01-01', null), '- [ ] a ');
      expect(dated('- [ ] 📅 2026-01-01', null), '- [ ]');
      expect(
        dated('- [ ] a 📅 2026-01-01 #t 📅 2026-01-02', null),
        '- [ ] a #t',
      );
    });
    test('goes after one that Tasks cannot read', () {
      expect(
        dated('- [ ] a 📅 2026-01-01 later', day),
        '- [ ] a 📅 2026-01-01 later 📅 $day',
      );
    });
    test('is refused where Tasks could not read it', () {
      expect(dated('- [ ] a\t^x', day), isNull);
    });
    test('never breaks the checkbox', () {
      for (final f in ['⏫', '⏳ 2026-01-01', '➕ 2026-01-01', '🆔 a']) {
        final open = dated('- [ ] 📅 2026-12-29$f', null)!;
        expect(open, '- [ ] $f');
        expect(TodoLine.tryParse(open), isNotNull);
        final unticked = TodoLine.tryParse('- [x] ✅ 2026-12-29$f')!.untick();
        expect(TodoLine.tryParse(unticked)?.done, isFalse, reason: unticked);
      }
    });
    test('can be added and removed without a trace', () {
      for (final line in [
        '- [ ] a', '- [ ] 회의 #집 ^id ', '> 1) [ ] 准备 ⏳ 2026-01-01', //
        '- [ ] ', '- [ ] a 📅 2026-01-01 later',
      ]) {
        expect(dated(dated(line, day)!, null), line);
      }
    });
  });

  group('changing a date in a note', () {
    test('changes only that line', () async {
      files.put('n.md', '\uFEFFx\r\n- [ ] a\r\n- [ ] b');
      await vault.scan();
      expect(await vault.setDue(vault.todos[0], day), EditResult.saved);
      expect(files.text('n.md'), 'x\r\n- [ ] a 📅 $day\r\n- [ ] b');
      expect(files.notes['n.md']!.take(3), [0xEF, 0xBB, 0xBF]);
      expect(vault.todos[0].parsed.due, day);
      expect(await vault.setDue(vault.todos[0], null), EditResult.saved);
      expect(files.notes['n.md'], utf8.encode('\uFEFFx\r\n- [ ] a\r\n- [ ] b'));
    });
    test('writes nothing if it is the same, repeating or done', () async {
      files.put('n.md', '- [ ] a 📅 $day\n- [ ] b 🔁 every day\n- [x] c\n');
      await vault.scan();
      final [a, b, c] = vault.todos;
      expect(await vault.setDue(a, day), EditResult.ignored);
      expect(await vault.setDue(b, day), EditResult.repeats);
      expect(await vault.setDue(c, day), EditResult.ignored);
      expect(files.writes, 0);
    });
    test('refuses if the line changed or has a twin', () async {
      files.put('n.md', '- [ ] a\n');
      await vault.scan();
      final todo = vault.todos.single;
      files.put('n.md', '- [ ] a!\n');
      expect(await vault.setDue(todo, day), EditResult.lineChanged);
      files.put('n.md', '- [ ] a\n- [ ] a\n');
      expect(await vault.setDue(todo, day), EditResult.ambiguous);
      expect(files.writes, 0);
    });
  });

  group('adding a todo', () {
    test('makes the file at the top of the vault', () async {
      files.put('sub/$file', 'mine');
      expect(await vault.add('a'), EditResult.saved);
      expect(files.text(file), '- [ ] a\n');
      expect(files.text('sub/$file'), 'mine');
      expect(vault.todos.single.parsed.text, 'a');
    });
    for (final (what, before, after) in [
      ('after the last line', 'x\n', 'x\n- [ ] a 📅 $day\n'),
      ('without a final newline', '# T\nx', '# T\nx\n- [ ] a 📅 $day'),
      ('with Windows line endings', 'x\r\n', 'x\r\n- [ ] a 📅 $day\r\n'),
      ('after blank lines', 'x\n\n\n', 'x\n\n\n- [ ] a 📅 $day\n'),
      ('to an empty file', '', '- [ ] a 📅 $day\n'),
      ('after a byte order mark', '\uFEFFx\n', '\uFEFFx\n- [ ] a 📅 $day\n'),
      ('after properties', '---\na: 1\n---', '---\na: 1\n---\n- [ ] a 📅 $day'),
    ]) {
      test(what, () async {
        files.put(file, before);
        expect(await vault.add('a', due: day), EditResult.saved);
        expect(files.notes[file], utf8.encode(after));
        expect(files.creates, 0);
      });
    }
    test('keeps pasted lines in one todo', () async {
      await vault.add('  a\n- [ ] b\r\n\tc ');
      expect(files.text(file), '- [ ] a - [ ] b c\n');
    });
    test('a picked date replaces a typed one', () async {
      await vault.add('a 📅 2026-01-01', due: day);
      await vault.add('b 📅 2026-01-01');
      expect(files.text(file), '- [ ] a 📅 $day\n- [ ] b 📅 2026-01-01\n');
    });
    test('allows two identical ones', () async {
      await Future.wait([vault.add('a'), vault.add('a')]);
      expect(files.text(file), '- [ ] a\n- [ ] a\n');
    });
    test('refuses if the file ends in a code block', () async {
      for (final text in ['```\n', '- [ ] a\n```\ncode']) {
        files.put(file, text);
        expect(await vault.add('a'), EditResult.endsInCode);
        expect(files.text(file), text);
      }
    });
    test('refuses a file that is not valid UTF-8', () async {
      files.put(file, [0xFF, 10]);
      expect(await vault.add('a'), EditResult.notUtf8);
      expect(files.notes[file], [0xFF, 10]);
    });
    test('leaves an edit made at the same moment alone', () async {
      files.put(file, 'x\n');
      files.beforeWrite = () => files.put(file, 'theirs\n');
      expect(await vault.add('a'), EditResult.lineChanged);
      expect(files.text(file), 'theirs\n');
    });
    test('waits until a damaged file is repaired', () async {
      files.put(file, 'x\n');
      files.onWrite = (path, bytes) {
        files.put(path, bytes.take(bytes.length - 2).toList());
        files.onWrite = (_, _) => throw const FileSystemException('disk full');
      };
      expect(await vault.add('a'), EditResult.notRestored);
      final damaged = files.text(file);
      expect(await vault.add('b'), EditResult.notRestored);
      expect(files.text(file), damaged);
      expect((await vault.scan()).repairs, [(file, Recovery.repaired)]);
      expect(await vault.add('b'), EditResult.saved);
      expect(files.text(file), 'x\n- [ ] b\n');
    });
    test('says when the folder is gone', () async {
      files.lost = true;
      await expectLater(vault.add('a'), throwsA(isA<VaultLost>()));
    });
    test('knows it was saved if another app wrote straight after', () async {
      files.put(file, 'x\n');
      files.onWrite = (path, bytes) =>
          files.put(path, '${utf8.decode(bytes)}theirs\n');
      expect(await vault.add('a'), EditResult.saved);
      expect(files.text(file), 'x\n- [ ] a\ntheirs\n');
      expect(vault.todos.single.parsed.text, 'a');
      files.onWrite = (path, _) => files.put(path, '- [ ] a\n');
      expect(await vault.add('a'), EditResult.changedMeanwhile);
    });
    test('stopped at every byte, the file is whole again', () async {
      for (final before in ['', 'x 가\n', 'x']) {
        final b = utf8.encode(before);
        final a = Note.parse(file, b).appendLines(['- [ ] 가']);
        for (var k = 0; k <= a.length; k++) {
          for (final f in tmp.listSync()) {
            f.deleteSync();
          }
          await Backups(tmp).begin('vault', file, b, a, DateTime(2026, 12, 30));
          files.put(file, [...a.take(k), ...b.skip(k)]);
          await vault.recover();
          final now = files.text(file);
          expect(now == before || now == utf8.decode(a), isTrue, reason: '$k');
        }
      }
    });
  });

  test('sections', () {
    const today = '2026-12-30';
    expect(sectionOf('2026-12-29', today), Section.overdue);
    expect(sectionOf(today, today), Section.today);
    expect(sectionOf('2027-01-01', today), Section.upcoming);
    expect(sectionOf(null, today), Section.inbox);
    final note = Note.parse(
      'a.md',
      utf8.encode(
        '- [ ] c 📅 2027-02-01\n- [ ] a 📅 2027-01-01\n- [ ] b 📅 2027-01-01\n'
        '- [ ] bad 📅 2026-02-30\n- [ ] mid 📅 2026-01-01 x\n',
      ),
    );
    final s = inSections(note.todos, today);
    expect(
      [for (final t in s[Section.upcoming]!) t.parsed.text],
      [
        'a', 'b', 'c', //
      ],
    );
    expect(s[Section.inbox]!.length, 2);
  });

  group('the fast route', () {
    test('is only for the list, never for a change', () async {
      files.put('a.md', '- [ ] a');
      await vault.scan();
      expect(files.peeks, 1);
      final todo = vault.todos.single;
      expect(await vault.setDue(todo, day), EditResult.saved);
      expect(await vault.setDone(vault.todos.single, true), EditResult.saved);
      expect(await vault.add('b'), EditResult.saved);
      await vault.recover();
      expect(files.peeks, 1);
      expect(files.reads.length, greaterThan(6));
    });
    test('reads reported notes, but not hidden or other files', () async {
      files
        ..put('a.md', '- [ ] a')
        ..put('.trash/b.md', '- [ ] b')
        ..put('c.txt', '- [ ] c');
      await vault.update(['a.md', '.trash/b.md', 'c.txt']);
      expect(vault.todos.single.raw, '- [ ] a');
      expect(files.reads, ['a.md']);
      files.put('a.md', [0xff]);
      await vault.update(['a.md']);
      expect(vault.todos, isEmpty);
      expect(vault.unreadable, ['a.md']);
      expect(vault.noteCount, 1);
      files.put('a.md', '- [ ] mended');
      await vault.update(['a.md']);
      expect(vault.unreadable, isEmpty);
      expect(vault.noteCount, 1);
    });
    test('forgets an unreadable note once it is gone', () async {
      files.put('a.md', [0xff]);
      for (final look in [
        () => vault.update(['a.md']),
        () => vault.scan(),
      ]) {
        files.put('a.md', [0xff]);
        await vault.scan();
        expect(vault.unreadable, ['a.md']);
        files.notes.remove('a.md');
        await look();
        expect(vault.unreadable, isEmpty);
        expect(vault.noteCount, 0);
      }
    });
    test('has a reported note read again by the next scan', () async {
      files.put('a.md', '- [ ] a');
      await vault.scan();
      await vault.update(['a.md']);
      expect((await vault.scan()).reread, 1);
      expect((await vault.scan()).reread, 0);
    });
    test('waits for a change being saved', () async {
      files.put('a.md', '- [ ] a');
      await vault.scan();
      final order = <String>[];
      files.beforeWrite = () => order.add('write');
      await Future.wait([
        vault.setDone(vault.todos.single, true).then((_) => order.add('saved')),
        vault.update(['a.md']).then((_) => order.add('updated')),
      ]);
      expect(order, ['write', 'saved', 'updated']);
      expect(vault.todos.single.parsed.done, isTrue);
    });
  });
}
