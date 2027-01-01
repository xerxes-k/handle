import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:handle/core/backups.dart';
import 'package:handle/core/event_line.dart';
import 'package:handle/core/links.dart';
import 'package:handle/core/note.dart';
import 'package:handle/core/todo_line.dart';
import 'package:handle/core/vault.dart';
import 'package:handle/core/vault_files.dart';

import 'fake_files.dart';

const d = '2026-12-29';
const When allDay = (date: d, until: null, start: null, end: null);
const When timed = (date: d, until: null, start: 840, end: 900);

EventLine? parse(String line) => EventLine.tryParse(line);
List<String> found(String note) => [
  for (final e in Note.parse('n.md', utf8.encode(note)).events) e.raw,
];

void main() {
  group('an event line', () {
    test('has a date, and perhaps times and a last day', () {
      final e = parse('- ALM meeting [event:: $d] [time:: 14:00-15:00]')!;
      expect((e.text, e.when), ('ALM meeting', timed));
      expect(parse('- Offsite [event:: $d]')!.when, allDay);
      expect(parse('- Trip [event:: $d] [end:: 2027-01-02]')!.when, (
        date: d,
        until: '2027-01-02',
        start: null,
        end: null,
      ));
      expect(
        parse('- T [event:: $d] [end:: 2027-01-02] [time:: 14:00-11:00]')!.when,
        (date: d, until: '2027-01-02', start: 840, end: 660),
      );
    });
    test('may use any list mark, indentation, order and spacing', () {
      for (final line in [
        '* a [event:: $d]', '+ a [event:: $d]', '1. a [event::$d]', //
        '2) a [ event :: $d ]', '\t- a [event:: $d] ^id', '> - a [event:: $d]',
        '- [event:: $d] a', '- a [Event:: $d]  ', '- - a [event:: $d]',
      ]) {
        expect(parse(line)?.when, allDay, reason: line);
        expect(parse(line)?.text, 'a', reason: line);
      }
      expect(parse('- a [event:: $d] b [time:: 9:05] c')!.text, 'a b c');
      expect(parse('- a [event:: $d] [time:: 9:05]')!.when.start, 545);
    });
    test('that ends before it starts runs into the next day', () {
      expect(parse('- a [event:: 2026-12-31] [time:: 22:00-01:00]')!.when, (
        date: '2026-12-31',
        until: '2027-01-01',
        start: 1320,
        end: 60,
      ));
      expect(parse('- a [event:: $d] [time:: 22:00-24:00]')!.when.until, null);
    });
    test('with an unreadable time or last day still shows', () {
      for (final odd in [
        '[time:: noon]', '[time:: 25:00-26:00]', '[time:: 14:60]', //
        '[time:: ]', '[end:: soon]', '[end:: 2026-02-30]', '[end:: 2026-12-01]',
        '[end:: $d]',
      ]) {
        expect(parse('- a [event:: $d] $odd')?.when, allDay, reason: odd);
      }
      expect(parse('- a [event:: $d] [time:: noon]')!.oddTime, 'noon');
      expect(parse('- a [event:: $d] [time:: 14:00]')!.oddTime, isNull);
    });
    test('is never a checkbox, plain text, code or an impossible date', () {
      for (final line in [
        '- [ ] a [event:: $d]', '- [x] a [event:: $d]', '- [-] a [event:: $d]',
        '- - [ ] a [event:: $d]', 'a [event:: $d]', '# a [event:: $d]', //
        '- a [event:: 2026-02-30]', '- a [event:: ]', '- a event:: $d',
        '- write `[event:: $d]`', '- ``[event:: $d]``', '-a [event:: $d]',
      ]) {
        expect(parse(line), isNull, reason: line);
      }
      expect(parse('- `x` a [event:: $d]')?.text, '`x` a');
    });
    test('shows links by name', () {
      String title(String s) => parse('- $s [event:: $d]')!.title;
      expect(title('[[ALM 12-29]]'), 'ALM 12-29');
      expect(title('see [[work/ALM|the meeting]] now'), 'see the meeting now');
      expect(title('[[work/ALM]]'), 'ALM');
      expect(title('회의 [[김]]'), '회의 김');
    });
  });

  group('changing an event line', () {
    String? change(String line, {String? text, When? when}) {
      final e = parse(line)!;
      return e.changed(text: text ?? e.text, when: when ?? e.when);
    }

    test('replaces only what differs', () {
      const line = '\t* a  b [time:: 9:00-10:00]  [event::$d] #t ^x  ';
      expect(change(line), line);
      expect(
        change(
          line,
          when: (date: '2027-01-05', until: null, start: 540, end: 600),
        ),
        '\t* a  b [time:: 9:00-10:00]  [event::2027-01-05] #t ^x  ',
      );
      expect(
        change(line, when: (date: d, until: null, start: 540, end: 660)),
        '\t* a  b [time:: 09:00-11:00]  [event::$d] #t ^x  ',
      );
    });
    test('adds and removes times and a last day', () {
      const plain = '- a [event:: $d] ^x';
      expect(
        change(plain, when: timed),
        '- a [event:: $d] [time:: 14:00-15:00] ^x',
      );
      const long = (date: d, until: '2027-01-02', start: 840, end: 660);
      const both =
          '- a [event:: $d] [end:: 2027-01-02] [time:: 14:00-11:00] ^x';
      expect(change(plain, when: long), both);
      expect(change(both, when: allDay), plain);
    });
    test('writes the last day of an event that passes midnight', () {
      expect(
        change(
          '- a [event:: $d]',
          when: (
            date: d, until: '2026-12-30', start: 1320, end: 60, //
          ),
        ),
        '- a [event:: $d] [end:: 2026-12-30] [time:: 22:00-01:00]',
      );
    });
    test('changes the title, and keeps the rest', () {
      expect(
        change('- a [event:: $d] [x:: y] ^x', text: 'b'),
        '- b [event:: $d] ^x',
      );
      expect(
        change('- a [event:: $d] ^x', text: '[[a 12-29]]'),
        '- [[a 12-29]] [event:: $d] ^x',
      );
      expect(change('- [event:: $d] a', text: 'b'), '- [event:: $d] b');
      expect(change('- [event:: $d]', text: 'b'), '- b [event:: $d]');
    });
    test('keeps an odd time, but drops a last day that is wrong', () {
      const next = (date: '2026-01-01', until: null, start: null, end: null);
      expect(
        change('- a [event:: $d] [time:: noon]', when: next),
        '- a [event:: 2026-01-01] [time:: noon]',
      );
      expect(
        change('- a [event:: $d] [end:: 2026-12-01]', when: next),
        '- a [event:: 2026-01-01]',
      );
    });
    test('is refused if it would not read back the same', () {
      for (final text in [
        '', ' ', '[ ] a', '[x] a', 'a [event:: 2020-01-01]', 'a\nb', //
        'a [time:: 09:00]', '- [ ] a', ' a',
      ]) {
        expect(change('- z [event:: $d]', text: text), isNull, reason: text);
      }
      for (final When when in [
        (date: '2026-02-30', until: null, start: null, end: null),
        (date: d, until: d, start: null, end: null),
        (date: d, until: '2026-12-01', start: null, end: null),
        (date: d, until: null, start: 900, end: 840),
        (date: d, until: null, start: null, end: 840),
        (date: d, until: null, start: 1440, end: null),
      ]) {
        expect(change('- z [event:: $d]', when: when), isNull, reason: '$when');
      }
    });
    test('makes a new line', () {
      expect(EventLine.make('Offsite', allDay), '- Offsite [event:: $d]');
      expect(
        EventLine.make('A', timed),
        '- A [event:: $d] [time:: 14:00-15:00]',
      );
      expect(EventLine.make('[ ] A', timed), isNull);
    });
  });

  test('events are found outside code and properties, with their twins', () {
    expect(
      found(
        '---\n- p [event:: $d]\n---\n- a [event:: $d]\n```\n- c [event:: $d]\n'
        '```\n- [ ] t [event:: $d]\n  - b [event:: $d]\n',
      ),
      ['- a [event:: $d]', '  - b [event:: $d]'],
    );
    final twins = Note.parse(
      'n.md',
      utf8.encode('- a [event:: $d]\n- a [event:: $d]\n- b [event:: $d]'),
    ).events;
    expect([for (final e in twins) e.hasTwin], [true, true, false]);
  });

  group('in a vault', () {
    late Directory tmp;
    late FakeFiles files;
    late Vault vault;
    Vault open() =>
        Vault(files, Backups(tmp), now: () => DateTime(2026, 12, 30));
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('handle-test');
      files = FakeFiles();
      vault = open();
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('events come from any note, and todos stay apart', () async {
      files.put('b.md', '- b [event:: $d]\n- [ ] t [event:: $d]\n');
      files.put('업무/a.md', '- a [event:: $d]\n');
      await vault.scan();
      expect([for (final e in vault.events) e.parsed.text], ['b', 'a']);
      expect(vault.todos.single.path, 'b.md');
      files.put('b.md', '- c [event:: $d]\n');
      files.notes.remove('업무/a.md');
      await vault.scan();
      expect([for (final e in vault.events) e.parsed.text], ['c']);
      expect(vault.todos, isEmpty);
    });

    test('a new event goes to the file of its month', () async {
      expect(await vault.addEvent(' A\n b ', timed), EditResult.saved);
      expect(
        await vault.addEvent('c', (
          date: '2027-01-02', until: null, start: null, end: null, //
        )),
        EditResult.saved,
      );
      expect(files.notes.keys, ['events/2026-12.md', 'events/2027-01.md']);
      expect(
        files.text('events/2026-12.md'),
        '- A b [event:: $d] [time:: 14:00-15:00]\n',
      );
      expect(vault.events.length, 2);
      files.put('events/2026-12.md', '\uFEFF# T\r\nx');
      expect(await vault.addEvent('d', allDay), EditResult.saved);
      expect(
        files.notes['events/2026-12.md'],
        utf8.encode('\uFEFF# T\r\nx\r\n- d [event:: $d]'),
      );
    });
    test('a new event that would not count is refused', () async {
      expect(await vault.addEvent('[ ] a', timed), EditResult.unsafe);
      expect(await vault.addEvent(' ', timed), EditResult.unsafe);
      expect(files.creates, 0);
      files.put('events/2026-12.md', '```\ncode');
      expect(await vault.addEvent('a', timed), EditResult.endsInCode);
      expect(files.writes, 0);
    });

    test('an edit changes only its line, even to another month', () async {
      files.put('n.md', '\uFEFFx\r\n- a [event:: $d]\r\n- b [event:: $d]');
      await vault.scan();
      final result = await vault.changeEvent(vault.events[0], 'A', (
        date: '2027-02-01', until: null, start: null, end: null, //
      ));
      expect(result, EditResult.saved);
      expect(
        files.notes['n.md'],
        utf8.encode('\uFEFFx\r\n- A [event:: 2027-02-01]\r\n- b [event:: $d]'),
      );
      expect(files.creates, 0);
      expect(vault.events[0].parsed.text, 'A');
    });
    test('an edit never hides the lines below in a code block', () async {
      const note = '- a [event:: $d]\n- b [event:: $d]\n- [ ] t\n';
      files.put('n.md', note);
      await vault.scan();
      final e = vault.events.first;
      expect(await vault.changeEvent(e, '``` x', allDay), EditResult.unsafe);
      expect(await vault.changeEvent(e, '~~~', allDay), EditResult.unsafe);
      expect(files.text('n.md'), note);
      // Taking the time away would leave the marks first in the line.
      const odd = '- [time:: 9:00] ~~~ [event:: $d]\n- [ ] t\n';
      files.put('n.md', odd);
      await vault.scan();
      final o = vault.events.single;
      expect(
        await vault.changeEvent(o, o.parsed.text, allDay),
        EditResult.unsafe,
      );
      expect(files.text('n.md'), odd);
    });
    test('an edit or delete follows a line that moved', () async {
      files.put('n.md', '- a [event:: $d]\n');
      await vault.scan();
      final e = vault.events.single;
      files.put('n.md', 'new\n- a [event:: $d]\n');
      expect(await vault.changeEvent(e, 'b', allDay), EditResult.saved);
      expect(files.text('n.md'), 'new\n- b [event:: $d]\n');
      final moved = vault.events.single;
      files.put('n.md', '- b [event:: $d]\nnew\n'.replaceAll('new', '- n'));
      expect(await vault.deleteEvent(moved), EditResult.saved);
      expect(files.text('n.md'), '- n\n');
    });
    test('an edit or delete is refused if it cannot be told apart', () async {
      files.put('n.md', '- a [event:: $d]\n');
      await vault.scan();
      final e = vault.events.single;
      for (final (now, result) in [
        ('- a! [event:: $d]\n', EditResult.lineChanged),
        ('- [ ] a [event:: $d]\n', EditResult.lineChanged),
        ('- a [event:: $d]\n- a [event:: $d]\n', EditResult.ambiguous),
        ('```\n- a [event:: $d]\n', EditResult.lineChanged),
      ]) {
        files.put('n.md', now);
        expect(await vault.changeEvent(e, 'b', allDay), result, reason: now);
        expect(await vault.deleteEvent(e), result, reason: now);
        expect(files.text('n.md'), now);
      }
      // Seen as twins, so a single one left may be the other.
      files.put('n.md', '- a [event:: $d]\n- a [event:: $d]\n');
      await vault.scan();
      final twin = vault.events[1];
      files.put('n.md', '- a [event:: $d]\n');
      expect(await vault.deleteEvent(twin), EditResult.ambiguous);
      files.put('n.md', Uint8List.fromList([0x2d, 0xff]));
      expect(await vault.deleteEvent(twin), EditResult.notUtf8);
      files.notes.remove('n.md');
      expect(await vault.deleteEvent(twin), EditResult.noteMissing);
      expect(files.writes, 0);
    });
    test('of two twins, the chosen one is changed', () async {
      files.put('n.md', '- a [event:: $d]\nx\n\n- a [event:: $d]\n');
      await vault.scan();
      expect(await vault.deleteEvent(vault.events[1]), EditResult.saved);
      expect(files.text('n.md'), '- a [event:: $d]\nx\n\n');
    });

    for (final (what, before, after) in [
      ('the first line', '- a [event:: $d]\r\n- b\r\n', '- b\r\n'),
      ('the only line', '- a [event:: $d]\n', ''),
      ('a last line without an ending', 'x\r\n- a [event:: $d]', 'x'),
      ('before a blank line', '- z\n- a [event:: $d]\n\ntext', '- z\n\ntext'),
      ('before a heading', '- a [event:: $d]\n# T', '# T'),
      ('a nested one', '- z\n  - a [event:: $d]\n- y', '- z\n- y'),
      ('in a quote', '> - a [event:: $d]\n> - b\n', '> - b\n'),
      ('after a byte order mark', '\uFEFF- a [event:: $d]\n- b', '\uFEFF- b'),
    ]) {
      test('delete removes $what', () async {
        files.put('n.md', before);
        await vault.scan();
        expect(await vault.deleteEvent(vault.events.single), EditResult.saved);
        expect(files.notes['n.md'], utf8.encode(after));
        expect(vault.events, isEmpty);
      });
    }
    for (final below in [
      '  - child', '\t- [ ] child', '  text', 'text', '\n    text', '---', //
      '===', '  > quote', '  ```\n  code\n  ```', '| a |',
    ]) {
      test('delete is refused above ${jsonEncode(below)}', () async {
        final note = '- z\n- a [event:: $d]\n$below\n';
        files.put('n.md', note);
        await vault.scan();
        expect(
          await vault.deleteEvent(vault.events.single),
          EditResult.hasLinesBelow,
        );
        expect(files.text('n.md'), note);
      });
    }

    test('a delete cut off at any byte is repaired', () async {
      const before = '- z\n- 회의 [event:: $d]\n- b\n- c longer line\n';
      const after = '- z\n- b\n- c longer line\n';
      final old = utf8.encode(before), short = utf8.encode(after);
      for (var cut = 0; cut <= short.length; cut++) {
        files.put('n.md', before);
        vault = open();
        await vault.scan();
        files.onWrite = (path, bytes) {
          expect(bytes, short);
          files.put(path, [...bytes.take(cut), ...old.skip(cut)]);
          files.lost = true;
        };
        try {
          await vault.deleteEvent(vault.events.single);
        } on VaultLost {
          // As if the app had been stopped.
        }
        files.lost = false;
        await open().recover();
        expect(files.text('n.md'), before, reason: 'cut at $cut');
      }
    });

    test('two quick deletes remove one event', () async {
      files.put('n.md', '- a [event:: $d]\n- b [event:: $d]\n');
      await vault.scan();
      final e = vault.events.first;
      final results = await Future.wait([
        vault.deleteEvent(e),
        vault.deleteEvent(e),
      ]);
      expect(results, [EditResult.saved, EditResult.ignored]);
      expect(files.text('n.md'), '- b [event:: $d]\n');
    });

    test('a todo is added with the name of its event', () async {
      expect(
        await vault.add('Slides', due: d, event: 'ALM 12-29'),
        EditResult.saved,
      );
      expect(files.text(Vault.todoFile), '- [ ] Slides [[ALM 12-29]] 📅 $d\n');
      expect(files.notes.keys, [Vault.todoFile]);
    });
  });

  group('from the audit:', () {
    late FakeFiles files;
    late Vault vault;
    setUp(() {
      files = FakeFiles();
      final tmp = Directory.systemTemp.createTempSync('handle-test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      vault = Vault(files, Backups(tmp), now: () => DateTime(2026, 12, 30));
    });

    test('a new time leaves odd spacing in the text alone', () async {
      const text = '[[A  B]]\u3000x';
      files.put('a.md', '- $text [event:: $d] [time:: 14:00-15:00] room  4\n');
      await vault.scan();
      final e = vault.events.single;
      // As the form's text field may give it back.
      expect(
        await vault.changeEvent(e, Vault.oneLine(e.parsed.text), allDay),
        EditResult.saved,
      );
      expect(files.text('a.md'), '- $text [event:: $d] room  4\n');
    });

    for (final (text, name) in [
      ('Review [doc](https://ex.com/a?b=1#c)', 'Review doc'),
      ('Call https://ex.com/a', 'Call'),
      ('Dinner #family', 'Dinner'),
      ('Dinner [place:: Jeju]', 'Dinner'),
    ]) {
      test('naming keeps all of "$text"', () async {
        files.put('a.md', '- $text [event:: $d]\n');
        await vault.scan();
        final e = vault.events.single;
        expect(suggestName(e.parsed.text, d, vault.events), name);
        expect(await vault.nameEvent(e, name), EditResult.saved);
        expect(files.text('a.md'), '- $text [[$name]] [event:: $d]\n');
        expect(nameOf(vault.events.single, vault.events), name);
      });
    }

    test('a plain title still becomes the name', () {
      expect(withName('Team #1: C# talk', 'x'), '[[x]]');
    });

    for (final other in ['Events/2026-12.md', 'EVENTS/2025-01.md']) {
      test('$other: a new event is listed once', () async {
        files.put(other, '- a [event:: $d]\n');
        await vault.scan();
        expect(await vault.addEvent('b', allDay), EditResult.saved);
        expect(vault.events, hasLength(2));
        final folder = other.split('/').first;
        expect(
          files.text('$folder/2026-12.md'),
          endsWith('- b [event:: $d]\n'),
        );
        await vault.update(['$folder/2026-12.md']);
        expect(vault.events, hasLength(2));
      });
    }
    test('an empty Events folder: a new event is listed once', () async {
      files.folders.add('Events/');
      await vault.scan();
      expect(await vault.addEvent('b', allDay), EditResult.saved);
      await vault.update(['Events/2026-12.md']);
      expect(vault.events.single.path, 'Events/2026-12.md');
    });

    test('a link goes before fields that were typed', () async {
      for (final (typed, line) in [
        ('call 📅 2026-12-30', 'call [[ALM]] 📅 2026-12-30'),
        ('call ⏫ 📅 2026-12-30', 'call [[ALM]] ⏫ 📅 2026-12-30'),
        ('📅 2026-12-30', '[[ALM]] 📅 2026-12-30'),
        ('call', 'call [[ALM]]'),
        ('call #work', 'call [[ALM]] #work'),
      ]) {
        expect(await vault.add(typed, event: 'ALM'), EditResult.saved);
        expect(vault.todos.last.raw, '- [ ] $line');
        final dated = typed.contains('📅');
        expect(vault.todos.last.parsed.due, dated ? '2026-12-30' : null);
      }
    });

    test('an event stays in a todo if its name may be a person', () async {
      files.put(
        'a.md',
        '- lunch with [[Kim]] [event:: $d]\n'
            '- see https://a.b/c [[Talk]] [event:: $d]\n'
            '- [ ] gift for [[Kim]]\n- [ ] slides [[Talk]]\n- [x] x [[Kim]]\n',
      );
      await vault.scan();
      final [gift, slides, ticked] = vault.todos;
      expect(vault.eventIndex.hidden(gift), isEmpty);
      expect(vault.eventIndex.hidden(slides), {'talk'});
      expect(await vault.setEvent(ticked, from: 'Kim'), EditResult.ignored);
      expect(await vault.setEvent(gift, from: 'Kim'), EditResult.saved);
      expect(await vault.setEvent(slides, from: 'Talk'), EditResult.saved);
      expect(
        files.text('a.md'),
        endsWith('- [ ] gift for Kim\n- [ ] slides\n- [x] x [[Kim]]\n'),
      );
      expect(vault.eventIndex.of(vault.todos.first), isEmpty);
    });

    test('a line of many backticks is read quickly', () {
      final clock = Stopwatch()..start();
      expect(parse('- ${'`' * 100000} [event:: $d]')?.when, allDay);
      expect(clock.elapsedMilliseconds, lessThan(1000));
    });
  });
  group('the event of a todo', () {
    TodoLine todo(String text) => TodoLine.tryParse('- [ ] $text')!;

    test('is not part of its title, unless the sentence needs it', () {
      for (final (text, title) in [
        ('slides [[ALM]]', 'slides'),
        ('slides [[work/alm|it]] 📅 $d', 'slides'),
        ('slides [[ALM]] #work 📅 $d', 'slides #work'),
        ('slides #work [[ALM]] [[Fair]]', 'slides #work'),
        ('slides [[ALM]] [[wine]]', 'slides wine'),
        ('slides [[ALM]] [remind:: 1 day before] 📅 $d', 'slides'),
        ('slides 📅 $d [[ALM]]', 'slides 📅 $d'),
        ('ask [[ALM]] about it', 'ask ALM about it'),
        ('see ([[ALM]])', 'see (ALM)'),
        ('see ![[ALM]]', 'see !ALM'),
        ('[[ALM]]', 'ALM'),
        ('[[x|Call]] [[ALM]]', 'Call'),
        ('[[ALM]] [[Fair]]', 'ALM Fair'),
        ('[[ALM]] #work', 'ALM #work'),
        ('call [[Kim|her]]', 'call her'),
        ('', ''),
      ]) {
        expect(todo(text).title({'alm', 'fair'}), title, reason: text);
      }
    });

    test('is only a link of its own, not one that events share', () {
      final n = Note.parse(
        'n.md',
        utf8.encode(
          '- [[ALM]] with [[Kim]] [event:: $d]\n- see [[Kim]] [event:: $d]\n'
          '- [ ] call [[Kim]] [[ALM]] [[x]]\n',
        ),
      );
      final index = EventIndex(n.events);
      expect(index.hidden(n.todos.single), isEmpty);
      expect([for (final e in n.events) index.nameOf(e)], ['ALM', null]);
      expect(index.of(n.todos.single), n.events);
    });

    test('is found quickly, however many events share a name', () {
      final n = Note.parse(
        'n.md',
        utf8.encode(
          '${[for (var i = 0; i < 12000; i++) '- [[M $i]] with [[Kim]] [event:: $d]\n'].join()}'
          '- [ ] call [[Kim]]\n',
        ),
      );
      final index = EventIndex(n.events), todo = n.todos.single;
      final clock = Stopwatch()..start();
      for (var i = 0; i < 20; i++) {
        expect(todo.parsed.title(index.hidden(todo)), 'call Kim');
        for (final e in index.of(todo)) {
          index.nameOf(e);
        }
      }
      expect(clock.elapsedMilliseconds, lessThan(3000));
    });

    test('can be set, changed and removed, and the rest stays', () {
      for (final (text, from, to, changed) in [
        ('a', null, 'ALM', 'a [[ALM]]'),
        ('a  b ⏫ 📅 $d ^id ', null, 'ALM', 'a  b [[ALM]] ⏫ 📅 $d ^id '),
        (
          'a #t 🔁 every day 📅 $d',
          null,
          'ALM',
          'a [[ALM]] #t 🔁 every day 📅 $d',
        ),
        ('a [[x/alm|it]]  #t 📅 $d', 'ALM', 'Fair', 'a [[Fair]]  #t 📅 $d'),
        ('a [[ALM]] [[Kim]] 📅 $d', 'ALM', null, 'a [[Kim]] 📅 $d'),
        ('a [[ALM]] [[ALM#x]]', 'ALM', null, 'a'),
        ('a [[ALM]] [[Fair]]', 'ALM', 'Fair', 'a [[Fair]]'),
        ('a [[ALM]]', 'ALM', 'alm', 'a [[ALM]]'),
        (
          'a [[ALM]] [remind:: 1 day before] 📅 $d',
          'ALM',
          null,
          'a [remind:: 1 day before] 📅 $d',
        ),
        ('ask [[ALM|them]] now', 'ALM', 'Fair', 'ask them now [[Fair]]'),
        ('[[ALM]] 📅 $d', 'ALM', null, 'ALM 📅 $d'),
        ('[[ALM]] [[wine]]', 'ALM', null, '[[wine]]'),
        // The date can be read again.
        ('a 📅 $d [[ALM]]', 'ALM', null, 'a 📅 $d'),
        ('a 📅 $d [[ALM]]', 'ALM', 'Fair', 'a [[Fair]] 📅 $d'),
        // It would get another date.
        ('a 📅 2020-01-01 [[ALM]] 📅 $d', 'ALM', null, null),
      ]) {
        final line = todo(text);
        final result = line.withEvent(
          from: from,
          to: to,
          hidden: {'alm', 'fair'},
        );
        expect(result, changed == null ? null : '- [ ] $changed', reason: text);
        if (result == null || line.due == null && text.contains('📅')) continue;
        expect(
          TodoLine.tryParse(result)!.title({'alm', 'fair'}),
          line.title({'alm', 'fair'}),
          reason: text,
        );
      }
    });
  });

  group('names', () {
    Note note(String text) => Note.parse('n.md', utf8.encode(text));

    test('ignore folders, display text, headings and capitals', () {
      expect(
        linksIn('[[work/ALM 1|x]] [[alm 1#Part]] [[ALM 1.md]] ![[회의]] [[ ]]'),
        {'alm 1', '회의'},
      );
    });
    test('group todos and events from different notes', () {
      final n = note(
        '- [[ALM]] [event:: $d]\n- other [event:: $d]\n'
        '- [ ] slides [[x/alm|it]] 📅 $d\n- [ ] no\n- [x] done [[ALM]]\n',
      );
      final [alm, other] = n.events;
      expect([for (final t in todosOf(alm, n.todos)) t.line], [2, 4]);
      expect(todosOf(other, n.todos), isEmpty);
      final index = EventIndex(n.events);
      expect(index.of(n.todos.first).single, same(alm));
      expect(index.of(n.todos[1]), isEmpty);
    });
    test('of an event: its own link, not one it shares', () {
      final n = note(
        '- [[ALM]] [event:: $d]\n- see [[Kim]] [event:: $d]\n'
        '- lunch [[Kim]] [[Lunch 1]] [event:: $d]\n- plain [event:: $d]\n',
      );
      expect(
        [for (final e in n.events) nameOf(e, n.events)],
        ['ALM', null, 'Lunch 1', null],
      );
    });
    test('that are taken get the date', () {
      final n = note(
        '- [[ALM]] [event:: $d]\n- [[B 12-29]] [[b]] [event:: $d]',
      );
      String suggest(String s) => suggestName(s, d, n.events);
      expect(suggest('Free'), 'Free');
      expect(suggest('alm'), 'alm 12-29');
      expect(suggest('B'), 'B 2026-12-29');
      expect(suggest('a/b: [c] #1|2^'), 'a b c 1 2');
    });
  });
}
