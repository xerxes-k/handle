import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:handle/core/backups.dart';
import 'package:handle/core/note.dart';
import 'package:handle/core/todo_line.dart';
import 'package:handle/core/vault.dart';
import 'package:handle/core/vault_files.dart';

import '../tool/dir_files.dart';
import '../tool/make_vault.dart';
import 'fake_files.dart';

List<String> found(String text) => [
  for (final t in Note.parse('a.md', utf8.encode(text)).todos) t.parsed.text,
];
String? due(String body) => TodoLine.tryParse('- [ ] $body')!.due;

void main() {
  group('checkboxes', () {
    test('every list mark, at any indentation', () {
      expect(
        found(
          '- [ ] a\n* [ ] b\n+ [ ] c\n1. [ ] d\n23) [ ] e\n'
          '      - [ ] f\n\t\t\t* [ ] g\n> - [ ] h',
        ),
        ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'],
      );
    });
    test('open, done and other marks', () {
      expect(TodoLine.tryParse('- [ ] a')!.done, isFalse);
      expect(TodoLine.tryParse('- [x] a')!.done, isTrue);
      expect(TodoLine.tryParse('- [X] a')!.done, isTrue);
      for (final other in ['- [-] a', '- [/] a', '- [>] a', '- [] a']) {
        expect(TodoLine.tryParse(other), isNull, reason: other);
      }
    });
    test('things that only look like todos', () {
      for (final other in [
        '[ ] a',
        '-[ ] a',
        '- [ ]a',
        '- [ ](link)',
        'a - [ ] b',
      ]) {
        expect(TodoLine.tryParse(other), isNull, reason: other);
      }
    });
    test('Korean, Chinese and English', () {
      expect(found('- [ ] 보고서 준비\n- [ ] 准备报告\n- [ ] report'), [
        '보고서 준비',
        '准备报告',
        'report',
      ]);
    });
  });

  group('ignored blocks', () {
    test('code blocks', () {
      expect(found('```\n- [ ] no\n```\n- [ ] yes'), ['yes']);
      expect(found('~~~js\n- [ ] no\n```\n- [ ] no\n~~~\n- [ ] yes'), ['yes']);
      expect(found('````\n```\n- [ ] no\n````\n- [ ] yes'), ['yes']);
      expect(found('- item\n  ```\n  - [ ] no\n  ```\n- [ ] yes'), ['yes']);
      expect(found('- ```\n  - [ ] no\n  ```\n- [ ] yes'), ['yes']);
      expect(found('```\n- [ ] no\n``` x\n- [ ] no\n```\n- [ ] yes'), ['yes']);
    });
    test('inline code is not a code block', () {
      expect(found('```code```\n- [ ] yes'), ['yes']);
    });
    test('an unclosed code block runs to the end', () {
      expect(found('- [ ] yes\n```\n- [ ] no'), ['yes']);
    });
    test('a code block in a quote ends with the quote', () {
      expect(found('> ```\n> - [ ] no\n- [ ] yes'), ['yes']);
    });
    test('a code block in a list item ends with the item', () {
      expect(found('- item\n  ```\n  code\n- [ ] yes'), ['yes']);
      expect(
        found('1. item\n   ```\n   - [ ] no\n\n   - [ ] no\ntext\n- [ ] yes'),
        ['yes'],
      );
      expect(found('- a\n\t- b\n\t\t```\n\t\t- [ ] no\n\t- [ ] yes'), ['yes']);
      expect(found('- a\n\t```\n\t- [ ] no\n\t```\n- [ ] yes'), ['yes']);
      expect(found('> - a\n>   ```\n>   - [ ] no\n> - [ ] yes'), ['yes']);
      // The end was meant, even if not indented like the start.
      expect(found('- a\n  ```\n  - [ ] no\n```\n- [ ] yes'), ['yes']);
    });
    test('a code block in a quote in a list item', () {
      expect(found('- > ```\n  > - [ ] no\n  > ```\n- [ ] yes'), ['yes']);
      expect(found('- > ```\n  > - [ ] no\n- [ ] yes'), ['yes']);
      expect(found('- > text\n  > - [ ] yes\n- [ ] too'), ['yes', 'too']);
      // The list goes on after the quote.
      for (final gap in ['\t', '    ']) {
        expect(found('- > q\n\n$gap```\n$gap- [ ] no\n$gap```\n- [ ] yes'), [
          'yes',
        ]);
        expect(found('- > q\n\n$gap```\n$gap- [ ] no\n- [ ] yes'), ['yes']);
      }
    });
    test('backticks indented by four spaces do not start one', () {
      expect(found('text\n\n    ```\n\n- [ ] yes'), ['yes']);
      expect(found('   ```\n- [ ] no\n   ```\n- [ ] yes'), ['yes']);
    });
    test('properties, only at the top', () {
      expect(found('---\na: 1\n- [ ] no\n---\n- [ ] yes'), ['yes']);
      expect(found('---\r\n- [ ] no\r\n---\r\n- [ ] yes'), ['yes']);
      expect(found('\uFEFF---\n- [ ] no\n---\n- [ ] yes'), ['yes']);
      expect(found('text\n---\n- [ ] yes\n---'), ['yes']);
      expect(found('---\n- [ ] yes'), ['yes']);
    });
  });

  group('due dates', () {
    test('read from the end, past known fields, tags and a block ID', () {
      const d = '2026-12-29';
      expect(due('a 📅 $d'), d);
      expect(due('a 📅$d'), d);
      expect(due('a 📅\uFE0F $d'), d);
      expect(due('a 📅 $d  '), d);
      expect(due('a 📅 $d ^abc-123'), d);
      expect(due('a 📅 $d #work #집/일'), d);
      expect(due('a 📅 $d #work ⏫ ➕ 2026-01-01 🛫 2026-01-02 ⏳ 2026-01-03'), d);
      expect(due('a 📅 $d 🔁 every week 🆔 a1 ⛔ b2,c3 🏁 delete'), d);
      expect(due('a 📅 $d ✅ 2026-12-30'), d);
    });
    test('stop at anything else', () {
      expect(due('a 📅 2026-12-29 later'), isNull);
      expect(due('a 📅 2026-12-29 [[note]]'), isNull);
      expect(due('a 📅 2026-12-29 ⏫ 나중'), isNull);
      expect(due('a 📅 2026-12-29.'), isNull);
      expect(due('a 📅 tomorrow'), isNull);
      expect(due('a 2026-12-29'), isNull);
    });
    test('impossible dates are not dates', () {
      for (final d in [
        '2026-02-30',
        '2026-13-01',
        '2026-00-10',
        '2027-02-29',
      ]) {
        expect(due('a 📅 $d'), isNull, reason: d);
      }
      expect(due('a 📅 2028-02-29'), '2028-02-29');
    });
    test('shown text leaves out the fields but keeps tags', () {
      final t = TodoLine.tryParse('- [ ] a [[b]] #c 📅 2026-12-29 #d ^id')!;
      expect(t.text, 'a [[b]] #c #d');
    });
  });

  test('a malformed list of IDs does not hang', () {
    final clock = Stopwatch()..start();
    due('a ⛔ x${' , x' * 5000}!');
    expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
    expect(due('a 📅 2026-12-29 ⛔ x , y,z'), '2026-12-29');
  });

  test('odd notes do not crash or hang', () {
    expect(found(''), isEmpty);
    expect(found('\uFEFF'), isEmpty);
    expect(found('---'), isEmpty);
    expect(found('- [ ]'), ['']);
    final clock = Stopwatch()..start();
    for (final filler in [
      'a',
      ' ',
      'a ',
      '#',
      ' #a',
      '🔁 ',
      '📅 2026-12-29 ',
      '`',
      '>',
    ]) {
      final line = '- [ ] ${filler * 200000}';
      found(line);
      found(filler * 200000);
      final t = TodoLine.tryParse(line)!;
      expect(TodoLine.tryParse(t.tick('2026-12-29'))!.untick() == line, isTrue);
    }
    expect(clock.elapsed, lessThan(const Duration(seconds: 20)));
  });

  group('scan', () {
    late Directory tmp;
    late FakeFiles files;
    late Vault vault;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('handle-test');
      files = FakeFiles();
      vault = Vault(files, Backups(tmp), excluded: {'templates'});
    });
    tearDown(() => tmp.deleteSync(recursive: true));
    List<String> texts() => [for (final t in vault.todos) t.parsed.text];

    test('skips hidden folders, excluded folders and other files', () async {
      for (final p in [
        'a.md', 'B.MD', '폴더/메모.md', //
        '.obsidian/no.md', '.trash/no.md', 'x/.hidden/no.md', '.no.md',
        'no.txt', 'templates/no.md',
      ]) {
        files.put(p, '- [ ] $p');
      }
      final r = await vault.scan();
      expect(texts(), ['B.MD', 'a.md', '폴더/메모.md']);
      expect(r.notes, 3);
    });

    test(
      'refresh reads only new and changed notes and drops deleted',
      () async {
        for (final p in ['same', 'edited', 'deleted', 'old name']) {
          files.put('$p.md', '- [ ] $p');
        }
        await vault.scan();
        files.reads.clear();
        files.put('edited.md', '- [ ] edited 2');
        files.put('new.md', '- [ ] new');
        files.put('new name.md', files.notes.remove('old name.md')!);
        files.notes.remove('deleted.md');
        final r = await vault.scan();
        expect(files.reads..sort(), ['edited.md', 'new name.md', 'new.md']);
        expect(r.reread, 3);
        expect(texts(), ['edited 2', 'old name', 'new', 'same']);
      },
    );

    test('reports notes it cannot read, every time', () async {
      files.put('bad.md', [0x2D, 0x20, 0xFF]);
      files.put('good.md', '- [ ] good');
      expect((await vault.scan()).unreadable, ['bad.md']);
      expect((await vault.scan()).unreadable, ['bad.md']);
      expect(texts(), ['good']);
    });

    test('says when the folder is gone, and works again after', () async {
      files.put('a.md', '- [ ] a');
      files.lost = true;
      await expectLater(vault.scan(), throwsA(isA<VaultLost>()));
      files.lost = false;
      expect((await vault.scan()).notes, 1);
    });

    test('finds every todo in a generated vault', () async {
      final root = Directory('${tmp.path}/vault');
      final open = makeVault(root, 300);
      final real = Vault(DirFiles(root), Backups(Directory('${tmp.path}/b')));
      final r = await real.scan();
      expect(r.notes, 300);
      expect(r.unreadable, isEmpty);
      expect(real.todos.where((t) => !t.parsed.done).length, open);
      expect((await real.scan()).reread, 0);
    });
  });

  test('the core uses no Flutter or Android code', () {
    for (final f in Directory('lib/core').listSync().whereType<File>()) {
      for (final line in f.readAsLinesSync()) {
        if (!line.startsWith('import ')) continue;
        expect(
          RegExp(
            r"import '(dart:(async|convert|io|typed_data)|[a-z_]+\.dart)';",
          ).hasMatch(line),
          isTrue,
          reason: '${f.path}: $line',
        );
      }
    }
  });

  test('a fingerprint sees any one-byte change', () {
    final a = Uint8List.fromList(List.filled(50, 32));
    final all = {fingerprint(a)};
    for (var i = 0; i < a.length; i++) {
      all.add(fingerprint(Uint8List.fromList(a)..[i] = 120));
    }
    expect(all.length, 51);
  });
}
