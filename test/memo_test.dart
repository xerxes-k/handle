import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:handle/core/backups.dart';
import 'package:handle/core/links.dart';
import 'package:handle/core/note.dart';
import 'package:handle/core/vault.dart';

import 'fake_files.dart';

const file = Vault.memoFile;

List<String> found(String note, [String path = file]) => [
  for (final m in Note.parse(path, utf8.encode(note)).memos) m.text,
];

void main() {
  group('memos are read', () {
    test('from any bullet of the memo file only', () {
      const note = '# Memos\n- a [[wine]]\n* b\n+ c\n1. d\ntext\n\n- e';
      expect(found(note), ['a [[wine]]', 'b', 'c', 'd\ntext', 'e']);
      expect(found(note, 'other.md'), isEmpty);
      expect(found(note, 'x/$file'), isEmpty);
    });
    test('with everything that belongs to them', () {
      expect(found('- a\n  b\n\n  c\n\n- d'), ['a\nb\n\nc', 'd']);
      expect(found('- a\n\t- b\n\t\t- c\n- d'), ['a\n- b\n\t- c', 'd']);
      expect(found('- a\r\n  b\r\n- c\r\n'), ['a\nb', 'c']);
      expect(found('-   a\n    b\n  c'), ['a\nb\nc']); // c just runs on
      expect(found('- a\n\nb\n- c'), ['a', 'c']);
      expect(found('- a\n# b\n- c'), ['a', 'c']);
      expect(found('- a\n> b\n- c'), ['a', 'c']);
      expect(found('- a\n  ```\n  - b\n\n  ```\n- c'), [
        'a\n```\n- b\n\n```',
        'c',
      ]);
      expect(found('- a\n - b'), ['a', 'b']);
    });
    test('but not todos, events, empty items, rules, code or properties', () {
      expect(
        found(
          '---\n- p\n---\n- [ ] t\n  - under t\n- [x] t\n- [-] t\n'
          '- e [event:: 2026-12-29]\n  under e\n- \n- - -\n* * *\n'
          '```\n- code\n```\n> - quoted\n- a',
        ),
        ['a'],
      );
      expect(found('- [a](b)\n- [x]y'), ['[a](b)', '[x]y']);
    });
    test('a todo inside a memo is both', () {
      final note = Note.parse(
        file,
        utf8.encode('- a\n  - [ ] t 📅 2026-12-29'),
      );
      expect(note.memos.single.text, 'a\n- [ ] t 📅 2026-12-29');
      expect(note.todos.single.parsed.text, 't');
    });
  });

  group('in a vault', () {
    late FakeFiles files;
    late Vault vault;
    late Directory tmp;
    setUp(() {
      files = FakeFiles();
      tmp = Directory.systemTemp.createTempSync('handle-test');
      vault = Vault(files, Backups(tmp), now: () => DateTime(2026, 12, 30));
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    Future<Memo> memo(String content, String text) async {
      files.put(file, content);
      await vault.scan();
      return vault.memos.firstWhere((m) => m.text == text);
    }

    test('newest first', () async {
      files.put(file, '- a\n- b\n');
      await vault.scan();
      expect(await vault.addMemo('c'), EditResult.saved);
      expect([for (final m in vault.memos) m.text], ['c', 'b', 'a']);
      await vault.scan();
      expect([for (final m in vault.memos) m.text], ['c', 'b', 'a']);
    });
    test('several lines become one bullet, without a date', () async {
      expect(
        await vault.addMemo('\n a [[wine]]\r\n  b  \n \n- c\n\n'),
        EditResult.saved,
      );
      expect(files.text(file), '- a [[wine]]\n    b  \n\n  - c\n');
      expect(vault.memos.single.text, 'a [[wine]]\n  b  \n\n- c');
    });
    test('a new memo keeps the style of the file', () async {
      files.put(file, [0xEF, 0xBB, 0xBF, ...utf8.encode('# 메모\r\n- a')]);
      expect(await vault.addMemo('b\nc'), EditResult.saved);
      expect(files.notes[file], [
        0xEF, 0xBB, 0xBF, //
        ...utf8.encode('# 메모\r\n- a\r\n- b\r\n  c'),
      ]);
    });
    test('a very long memo is saved whole', () async {
      final text = List.generate(5000, (i) => '줄 $i').join('\n');
      expect(await vault.addMemo(text), EditResult.saved);
      expect(vault.memos.single.text, text);
    });
    for (final text in [
      '[ ] a', '[x] a', '[/] a', 'a\n- [ ] b', 'a [event:: 2026-12-29]', //
      'a\n- b [event:: 2026-12-29]', '- -', ' \n ',
    ]) {
      test('${jsonEncode(text)} is refused', () async {
        files.put(file, '- a\n');
        expect(await vault.addMemo(text), EditResult.notOneMemo);
        final m = await memo('- a\n- z\n', 'a');
        expect(await vault.changeMemo(m, text), EditResult.notOneMemo);
        expect(files.writes, 0);
      });
    }
    test('nothing is added inside a code block', () async {
      files.put(file, '```\n- a\n');
      expect(await vault.addMemo('b'), EditResult.endsInCode);
      expect(files.writes, 0);
    });

    for (final (before, text, typed, after) in [
      ('- a\n- b\n- c', 'b', 'B', '- a\n- B\n- c'),
      // Only the changed line, whatever the others look like.
      (
        'x\r\n*   a  \r\n\tb\t \n   \r\n    c\r- z',
        'a  \nb\t \n\nc',
        'a  \nb\t \n\nd',
        'x\r\n*   a  \r\n\tb\t \n   \r\n    d\r- z',
      ),
      ('- a ^id\n- z', 'a ^id', 'b ^id', '- b ^id\n- z'),
      ('- a\n- z', 'a', 'a\nb\n\nc', '- a\n  b\n\n  c\n- z'),
      ('- a\n\tb\n- z', 'a\nb', 'a\nb\nc', '- a\n\tb\n\tc\n- z'),
      ('- a\n  b\n  c\n- z', 'a\nb\nc', 'a\nc', '- a\n  c\n- z'),
      ('- a\n  b\n  c', 'a\nb\nc', 'a', '- a'),
      ('- a\n  b\n  c\n- z', 'a\nb\nc', 'b\nc', '- b\n  c\n- z'),
      ('- a\n  b\n- z', 'a\nb', 'n\na\nb', '- n\n  a\n  b\n- z'),
      ('- a', 'a', 'a\nb', '- a\n  b'),
      ('10. a\n- z', 'a', 'a\nb', '10. a\n    b\n- z'),
      ('- a\nb\n- z', 'a\nb', 'a\nB', '- a\n  B\n- z'),
      ('-\n  a\n  b\n', '\na\nb', '\na\nc', '-\n  a\n  c\n'),
    ]) {
      test('${jsonEncode(before)} becomes ${jsonEncode(after)}', () async {
        final m = await memo(before, text);
        expect(await vault.changeMemo(m, typed), EditResult.saved);
        expect(files.text(file), after);
        expect(vault.memos.map((m) => m.text), contains(typed));
      });
    }
    test('saving without a change writes nothing', () async {
      final m = await memo(
        '-   a \n   \n\tb\n',
        'a \n\n b'.replaceAll(' b', 'b'),
      );
      expect(await vault.changeMemo(m, m.text), EditResult.ignored);
      expect(files.writes, 0);
    });

    for (final (before, text, after) in [
      ('- a\n- b\n  c\n\n  d\n- e', 'b\nc\n\nd', '- a\n- e'),
      ('- a\n- b\n  c', 'b\nc', '- a'),
      ('- a\r\n  b\r\n\r\ntext', 'a\nb', '\r\ntext'),
      ('- a', 'a', ''),
      ('- a\nruns on\n- b', 'a\nruns on', '- b'),
    ]) {
      test(
        'delete turns ${jsonEncode(before)} into ${jsonEncode(after)}',
        () async {
          final m = await memo(before, text);
          expect(await vault.deleteMemo(m), EditResult.saved);
          expect(files.text(file), after);
        },
      );
    }
    test('delete is refused with a todo or event inside, or if it would join '
        'others', () async {
      for (final (before, text) in [
        ('- a\n  - [ ] t', 'a\n- [ ] t'),
        ('- a\n  - e [event:: 2026-12-29]', 'a\n- e [event:: 2026-12-29]'),
        ('- a\n1. b\n  - c', 'b'),
      ]) {
        final m = await memo(before, text);
        expect(await vault.deleteMemo(m), EditResult.unsafe, reason: before);
      }
      expect(files.writes, 0);
    });
    test('a memo changed elsewhere is left alone', () async {
      final m = await memo('- a\n  b\n', 'a\nb');
      files.put(file, '- a\n  b\n  more\n');
      expect(await vault.changeMemo(m, 'x'), EditResult.lineChanged);
      expect(await vault.deleteMemo(m), EditResult.lineChanged);
      files.put(file, 'new\n\n- a\n  b\n');
      expect(await vault.changeMemo(m, 'a\nc'), EditResult.saved);
      expect(files.text(file), 'new\n\n- a\n  c\n');
    });
    for (final block in [
      '- a\n  > q\n  ```\n', '- a\ntext\n  ```\n', //
      '- a\n  > q\n\n  ```\n  code\n', '10. a\ntext\n    ```\n',
    ]) {
      test(
        'from the audit: after ${jsonEncode(block)} the rest stays',
        () async {
          const rest = '- b\n- [ ] t 📅 2026-12-31\n- e [event:: 2027-01-05]\n';
          files.put(file, '$block$rest');
          await vault.scan();
          expect((vault.todos.length, vault.events.length), (1, 1));
          expect([for (final m in vault.memos) m.text].first, 'b');
          expect(await vault.deleteMemo(vault.memos.last), EditResult.saved);
          expect(files.text(file), rest);
        },
      );
    }
    test('of two twins, the chosen one is changed, or none', () async {
      files.put(file, '- a\n  b\n- a\n  b\n');
      await vault.scan();
      final newest = vault.memos.first;
      files.put(file, '\n- a\n  b\n- a\n  b\n');
      expect(await vault.deleteMemo(newest), EditResult.ambiguous);
      await vault.scan();
      expect(await vault.changeMemo(vault.memos.first, 'c'), EditResult.saved);
      expect(files.text(file), '\n- a\n  b\n- c\n');
    });
    test('an event in the memo file can still be changed', () async {
      files.put(file, '- a\n- e [event:: 2026-12-29]\n- b\n');
      await vault.scan();
      final e = vault.events.single;
      expect(await vault.changeEvent(e, 'f', e.parsed.when), EditResult.saved);
      expect(await vault.deleteEvent(vault.events.single), EditResult.saved);
      expect(files.text(file), '- a\n- b\n');
    });
    test('a change cut off at any byte is repaired', () async {
      const before = '- a\n- b\n  가\n- c\n';
      for (final after in ['- a\n- c\n', '- a\n- b\n  나나\n\n  다\n- c\n']) {
        final b = utf8.encode(before), a = utf8.encode(after);
        for (var k = 0; k <= a.length; k++) {
          for (final f in tmp.listSync()) {
            f.deleteSync();
          }
          await Backups(tmp).begin('vault', file, b, a, DateTime(2026, 12, 30));
          files.put(file, [...a.take(k), ...b.skip(k)]);
          final v = Vault(
            files,
            Backups(tmp),
            now: () => DateTime(2026, 12, 30),
          );
          await v.recover();
          expect([before, after], contains(files.text(file)), reason: '$k');
        }
      }
    });

    test('in random files, a change only touches its memo', () async {
      final rnd = Random(4);
      const pieces = [
        '- a', '* b', '  c', '', '\td', '- [ ] t', '  - [ ] u', '```', //
        '  ```', 'text', '# h', '> q', '  > r', '1. n', '   o', '  ', '-   p',
        '- e [event:: 2026-12-29]', '- ', '---', '    x', ' - y', '- - z',
        '- ```', '~~~', '\t- w',
      ];
      const typed = ['new', 'new\n\nmore', 'a', '- x\n  y', '```\ncode\n```'];
      var saved = 0;
      for (var n = 0; n < 4000; n++) {
        final ends = ['\n', '\r\n'][rnd.nextInt(2)];
        final text = [
          for (var i = 2 + rnd.nextInt(9); i > 0; i--)
            pieces[rnd.nextInt(pieces.length)],
        ].join(ends);
        files.put(file, text);
        final before = Note.parse(file, utf8.encode(text));
        if (before.memos.isEmpty) continue;
        final m = before.memos[rnd.nextInt(before.memos.length)];
        final note = Note.parse(file, files.notes[file]!);
        final lines = text.split(ends);
        final above = lines.take(m.line).toList();
        final below = lines.skip(m.line + m.parsed.raw.length).toList();
        final remove = rnd.nextInt(3) == 0;
        final result = remove
            ? await vault.deleteMemo(m)
            : await vault.changeMemo(m, typed[rnd.nextInt(typed.length)]);
        final now = files.text(file);
        if (result != EditResult.saved) {
          expect(now, text);
          continue;
        }
        saved++;
        final after = now.split(ends);
        expect(after.take(above.length), above, reason: jsonEncode(text));
        if (below.isNotEmpty) {
          expect(
            after.skip(after.length - below.length),
            below,
            reason: jsonEncode(text),
          );
        }
        final then = Note.parse(file, files.notes[file]!);
        expect(then.todos.map((t) => t.raw), note.todos.map((t) => t.raw));
        expect(then.events.map((e) => e.raw), note.events.map((e) => e.raw));
        expect(then.memos.length, note.memos.length - (remove ? 1 : 0));
      }
      expect(saved, greaterThan(1500));
    });
  });

  group('links', () {
    List<Event> events(String s) => Note.parse('e.md', utf8.encode(s)).events;
    const day = '[event:: 2026-12-29]';

    test('of a memo, each once', () {
      expect(
        [for (final l in linksOf('[[a]] [[x/b|B]] [[A]] [[c#d]]')) l.shown],
        ['a', 'B', 'c'],
      );
    });
    test('lead to an event by its own name, else to a note', () {
      final all = events(
        '- [[ALM]] $day\n- x [[Kim]] $day\n- y [[Kim]] $day\n- z [[Lee]] '
        '[[Lee 2]] $day',
      );
      const paths = [
        'p/Kim.md',
        'ALM.md',
        'q/w.md',
        'w.md',
        'a#b.md',
        'q/a.md',
      ];
      expect(follow('alm', all, paths).event, all.first);
      expect(follow('Kim', all, paths), (event: null, note: 'p/Kim.md'));
      expect(follow('Kim', all, const []).event, all[1]);
      expect(follow('w', all, paths).note, 'w.md');
      expect(follow('q/w|W', all, paths).note, 'q/w.md');
      expect(follow('a', all, paths).note, 'q/a.md');
      expect(follow('./w', all, paths).note, 'w.md');
      expect(follow('../q/w', all, paths).note, 'q/w.md');
      expect(follow('none', all, paths), (event: null, note: null));
    });
    test('to notes with the same name say which', () {
      expect(
        [
          for (final n in linkable(['x/a.md', 'b.md', 'B/A.md', 'c#d.md']))
            n.link,
        ],
        ['[[B/A|A]]', '[[b]]', '[[x/a|a]]'],
      );
    });
    test('group memos with their event', () {
      final event = events('- [[ALM]] $day').single;
      final memos = Note.parse(
        file,
        utf8.encode('- a\n  [[x/alm|m]]\n- b\n'),
      ).memos;
      expect(memosOf(event, memos).single.text, 'a\n[[x/alm|m]]');
    });
  });
}
