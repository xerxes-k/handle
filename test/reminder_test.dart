import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:handle/core/backups.dart';
import 'package:handle/core/due_reminders.dart';
import 'package:handle/core/event_line.dart';
import 'package:handle/core/note.dart';
import 'package:handle/core/reminder.dart';
import 'package:handle/core/todo_line.dart';
import 'package:handle/core/vault.dart';

import 'fake_files.dart';

When on(String date, [int? start]) =>
    (date: date, until: null, start: start, end: null);

/// Checks notes one after the other, as Handle does.
class Checker {
  final notes = <String, String>{};
  final unreadable = <String>[];
  List<String> shown = [], plan = [];
  bool lost = false;

  /// What is shown at [time].
  List<String> at(String time) {
    final all = [
      for (final MapEntry(:key, :value) in notes.entries)
        if (!unreadable.contains(key)) Note.parse(key, utf8.encode(value)),
    ];
    final r = checkReminders(
      [for (final n in all) ...n.todos],
      [for (final n in all) ...n.events],
      DateTime.parse(time),
      shown: shown,
      plan: plan,
      unreadable: unreadable,
    );
    shown = r.shown;
    plan = r.plan;
    lost = r.lost;
    return [
      for (final s in r.show)
        s.item is Todo
            ? (s.item as Todo).parsed.text
            : (s.item as Event).parsed.title,
    ];
  }

  List<String> get times => [for (final k in plan) k.substring(0, 16)];
}

void main() {
  test('every form reads back, and gives the right time', () {
    final timed = on('2027-01-01', 10 * 60 + 5), day = on('2027-03-01');
    for (final (mark, atTimed, atDay, undated) in [
      ('at start', '2027-01-01 10:05', null, null),
      ('10 minutes before', '2027-01-01 09:55', null, null),
      ('1 minute before', '2027-01-01 10:04', null, null),
      ('1 hour before', '2027-01-01 09:05', null, null),
      ('11 hours before', '2026-12-31 23:05', null, null),
      ('1 day before', '2026-12-31 10:05', '2027-02-28 09:00', null),
      ('on the day, 09:00', '2027-01-01 09:00', '2027-03-01 09:00', null),
      ('1 day before, 09:00', '2026-12-31 09:00', '2027-02-28 09:00', null),
      ('2 days before, 18:30', '2026-12-30 18:30', '2027-02-27 18:30', null),
      (
        '2026-12-29 09:00',
        '2026-12-29 09:00',
        '2026-12-29 09:00',
        '2026-12-29 09:00',
      ),
    ]) {
      final r = Reminder.parse(mark)!;
      expect(r.mark, mark);
      expect(r.at(timed), atTimed, reason: mark);
      expect(r.at(day), atDay, reason: mark);
      expect(r.at(null), undated, reason: mark);
    }
    expect(Reminder.parse(' 1 Days before 9:00 ')?.mark, '1 day before, 09:00');
    expect(Reminder.parse('60 minutes before')?.mark, '1 hour before');
    expect(Reminder.parse('on the day')?.mark, 'on the day, 09:00');
    for (final bad in [
      '',
      'tomorrow',
      '2026-02-30 09:00',
      '2026-12-29',
      '2026-12-29 24:00',
      '1 day before, 9:60',
      '1 week before',
    ]) {
      expect(Reminder.parse(bad), isNull, reason: bad);
    }
  });

  test('a todo gets, changes and loses one without other changes', () {
    const one = DayReminder(1, 540), two = FixedReminder('2026-12-29', 600);
    for (final (line, marked) in [
      (
        '- [ ] Call broker 📅 2026-12-31',
        '- [ ] Call broker [remind:: 1 day before, 09:00] 📅 2026-12-31',
      ),
      (
        '\t* [ ]  odd   spaces  #work ⏫ 📅 2026-12-31 ^abc ',
        '\t* [ ]  odd   spaces [remind:: 1 day before, 09:00]  #work ⏫ '
            '📅 2026-12-31 ^abc ',
      ),
      (
        '- [ ] see https://a.b/c?d=1 [[ALM]] `x::y`',
        '- [ ] see https://a.b/c?d=1 [[ALM]] `x::y` '
            '[remind:: 1 day before, 09:00]',
      ),
      (
        '- [ ] 📅 2026-12-31',
        '- [ ] [remind:: 1 day before, 09:00] 📅 2026-12-31',
      ),
    ]) {
      final before = TodoLine.tryParse(line)!;
      expect(before.withReminder(one), marked);
      final after = TodoLine.tryParse(marked)!;
      expect(after.reminder, one);
      expect(after.text.replaceAll(' ', ''), before.text.replaceAll(' ', ''));
      expect(after.text, isNot(contains('remind')));
      expect(after.due, before.due);
      expect(after.withReminder(null), line);
      final changed = TodoLine.tryParse(after.withReminder(two)!)!;
      expect(changed.reminder, two);
      expect(changed.withReminder(one), marked);
      // Ticking and dates still work around it.
      expect(TodoLine.tryParse(after.tick('2026-12-30'))!.untick(), marked);
      expect(TodoLine.tryParse(after.withDue('2027-01-05')!)!.reminder, one);
    }
  });

  test('marks in code are text, and an unreadable one is told', () {
    final code = TodoLine.tryParse('- [ ] a `[remind:: at start]`')!;
    expect((code.reminder, code.oddReminder), (null, null));
    expect(code.text, 'a `[remind:: at start]`');
    final odd = TodoLine.tryParse('- [ ] a [Remind:: soon] b')!;
    expect((odd.reminder, odd.oddReminder, odd.text), (null, 'soon', 'a b'));
    expect(odd.withReminder(null), '- [ ] a b');
    expect(
      EventLine.tryParse('- a [event:: 2026-12-30] [remind:: soon]')!
          .oddReminder,
      'soon',
    );
  });

  test('an event gets, changes and loses one without other changes', () {
    const one = StartReminder(60);
    for (final (line, marked) in [
      (
        '- [[ALM]] x [event:: 2026-12-30] [time:: 14:00-15:00]  tail ^id',
        '- [[ALM]] x [event:: 2026-12-30] [time:: 14:00-15:00] '
            '[remind:: 1 hour before]  tail ^id',
      ),
      (
        '* [time:: 9:00] Trip [event::2026-12-30]',
        '* [time:: 9:00] Trip [event::2026-12-30] [remind:: 1 hour before]',
      ),
    ]) {
      final before = EventLine.tryParse(line)!;
      expect(before.withReminder(one), marked);
      final after = EventLine.tryParse(marked)!;
      expect((after.text, after.when), (before.text, before.when));
      expect(after.withReminder(null), line);
      // It stays when the event is edited, and follows it.
      final moved = after.changed(text: 'New', when: on('2027-01-05', 600))!;
      final event = EventLine.tryParse(moved)!;
      expect(event.text, 'New');
      expect(event.reminder!.at(event.when), '2027-01-05 09:00');
    }
  });

  test('all reminders of a line go, wherever they are', () {
    expect(
      TodoLine.tryParse('- [ ] Pay 📅 2026-12-31 [remind:: on the day, 09:00]')!
          .withReminder(null),
      '- [ ] Pay 📅 2026-12-31',
    );
    expect(
      EventLine.tryParse(
        '- T [event:: 2026-12-31] [remind:: at start] [remind:: 1 hour before]',
      )!.withReminder(null),
      '- T [event:: 2026-12-31]',
    );
  });

  test('random lines keep all but the reminder', () {
    final random = Random(5);
    const parts = [
      'a', 'b  c', '#tag', '[[L]]', '📅 2026-12-31', '⏫', '`x', '`', ' ', //
      '[remind:: at start]', '[remind:: 1 day before, 09:00]', '[x::y]',
      '🔁 every day', '✅ 2026-12-30', '[event:: 2026-12-30]', '[time:: 9:00]',
      '^id', '[', ']',
    ];
    const reminders = [null, StartReminder(10), DayReminder(0, 540)];
    var changedLines = 0;
    for (var i = 0; i < 30000; i++) {
      final text = [
        for (var n = random.nextInt(7); n >= 0; n--)
          parts[random.nextInt(parts.length)],
      ].join(random.nextBool() ? ' ' : '');
      final line = '- ${random.nextBool() ? '[ ] ' : ''}$text';
      final wanted = reminders[random.nextInt(3)];
      final todo = TodoLine.tryParse(line), event = EventLine.tryParse(line);
      final changed = todo != null
          ? todo.withReminder(wanted)
          : event?.withReminder(wanted);
      if (changed == null) continue;
      changedLines++;
      String bare(String s) =>
          s.replaceAll(RegExp(r'\[remind::[^\[\]]*\]'), '').replaceAll(' ', '');
      expect(bare(changed), bare(line), reason: line);
      final again = TodoLine.tryParse(changed);
      expect(
        todo != null ? again!.reminder : EventLine.tryParse(changed)!.reminder,
        wanted,
        reason: line,
      );
    }
    expect(changedLines, greaterThan(10000));
  });

  group('what is due', () {
    late Checker c;
    setUp(() => c = Checker());

    test('comes once, at its time, and is planned before', () {
      c.notes['a.md'] =
          '- [ ] call [remind:: 2026-12-30 09:00]\n'
          '- ALM [event:: 2026-12-30] [time:: 14:00] [remind:: 1 hour before]\n';
      expect(c.at('2026-12-30 08:59'), isEmpty);
      expect(c.times, ['2026-12-30 09:00', '2026-12-30 13:00']);
      expect(c.at('2026-12-30 09:00'), ['call']);
      expect(c.at('2026-12-30 09:00'), isEmpty);
      expect(c.at('2026-12-30 13:05'), ['ALM']);
      expect(c.at('2026-12-30 13:05'), isEmpty);
      expect(c.plan, isEmpty);
    });

    test('ticked, deleted and moved items stay quiet', () {
      const mark = '[remind:: on the day, 09:00] 📅 2026-12-30';
      c.notes['a.md'] = '- [ ] one $mark\n- [ ] two $mark\n- [ ] three $mark\n';
      c.at('2026-12-30 08:00');
      c.notes['a.md'] =
          '- [x] one $mark\n'
          '- [ ] three [remind:: on the day, 09:00] 📅 2026-12-31\n';
      expect(c.at('2026-12-30 09:00'), isEmpty);
      expect(c.at('2026-12-31 09:00'), ['three']);
    });

    test('an edit after it was shown brings nothing again', () {
      c.notes['a.md'] = '- [ ] cal [remind:: 2026-12-30 09:00]\n';
      expect(c.at('2026-12-30 09:00'), ['cal']);
      c.notes['a.md'] = '- [ ] call [remind:: 2026-12-30 09:00]\n';
      expect(c.at('2026-12-30 09:10'), isEmpty);
      c.notes['a.md'] = '- [ ] call Kim [remind:: 2026-12-30 09:00]\n';
      expect(c.at('2026-12-30 09:20'), isEmpty);
      // Moved to another note.
      c.notes['b.md'] = c.notes.remove('a.md')!;
      expect(c.at('2026-12-30 09:30'), isEmpty);
      // Another item for the same time, synced late.
      c.notes['b.md'] =
          '${c.notes['b.md']}- [ ] new [remind:: 2026-12-30 09:00]\n';
      expect(c.at('2026-12-30 11:00'), ['new']);
      // Ticking and unticking.
      c.notes['b.md'] = c.notes['b.md']!.replaceAll('[ ]', '[x]');
      expect(c.at('2026-12-30 11:10'), isEmpty);
      c.notes['b.md'] = c.notes['b.md']!.replaceAll('[x]', '[ ]');
      expect(c.at('2026-12-30 11:20'), isEmpty);
    });

    test('a new one is not taken for one that was put off or deleted', () {
      const mark = '[remind:: on the day, 09:00] 📅';
      c.notes['a.md'] = '- [ ] A $mark 2026-12-31\n- [ ] D $mark 2026-12-31\n';
      expect(c.at('2026-12-31 09:00'), ['A', 'D']);
      c.notes['a.md'] =
          '- [ ] A $mark 2027-01-02\n- [ ] x\n- [ ] B $mark 2026-12-31\n';
      expect(c.at('2026-12-31 11:00'), ['B']);
    });

    test('a late one comes for a day, an older one never', () {
      c.notes['a.md'] =
          '- [ ] old [remind:: 2026-12-29 08:59]\n'
          '- [ ] late [remind:: 2026-12-29 09:01]\n';
      expect(c.at('2026-12-30 09:00'), ['late']);
      expect(c.at('2026-12-31 09:00'), isEmpty);
      expect(c.at('2027-01-03 09:00'), isEmpty);
      expect(c.shown, isEmpty);
    });

    test('a clock that was wrong does not use it up', () {
      c.notes['a.md'] = '- [ ] a [remind:: 2026-12-30 09:00]\n';
      expect(c.at('2026-12-30 10:00'), ['a']);
      expect(c.at('2026-12-29 10:00'), isEmpty);
      expect(c.times, ['2026-12-30 09:00']);
      expect(c.at('2026-12-30 09:00'), ['a']);
    });

    test('a note that cannot be read keeps its place, and is told once', () {
      c.notes['a.md'] =
          '- [ ] a [remind:: 2026-12-30 09:00]\n'
          '- [ ] b [remind:: 2026-12-30 10:00]\n';
      c.at('2026-12-30 08:00');
      c.unreadable.add('a.md');
      expect(c.at('2026-12-30 08:30'), isEmpty);
      expect((c.lost, c.plan.length), (false, 2));
      expect(c.at('2026-12-30 09:00'), isEmpty);
      expect((c.lost, c.plan.length), (true, 1));
      c.at('2026-12-30 09:01');
      expect(c.lost, isFalse);
      c.unreadable.clear();
      expect(c.at('2026-12-30 09:30'), ['a']);
    });

    test('a tapped one is found, also after a change', () {
      c.notes['a.md'] =
          '- [ ] a [remind:: 2026-12-30 09:00]\n'
          '- [ ] b [remind:: 2026-12-30 10:00]\n';
      c.at('2026-12-30 09:00');
      final key = c.shown.single;
      String? found(String text) => findReminded(
        key,
        Note.parse('a.md', utf8.encode(text)).todos,
        const [],
      )?.raw;
      expect(found('- [ ] x\n${c.notes['a.md']}'), contains('] a ['));
      expect(
        found('- [x] a [remind:: 2026-12-30 09:00] ✅ 2026-12-30'),
        contains('[x] a'),
      );
      // Perhaps another one.
      expect(found('- [ ] new [remind:: 2026-12-30 09:00]'), isNull);
      expect(found('- [ ] b [remind:: 2026-12-30 10:00]'), isNull);
    });
  });

  group('in a note', () {
    late FakeFiles files;
    late Directory tmp;
    late Vault vault;
    setUp(() {
      files = FakeFiles();
      tmp = Directory.systemTemp.createTempSync('handle-test');
      vault = Vault(files, Backups(tmp), now: () => DateTime(2026, 12, 30, 7));
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('only that line changes', () async {
      files.put(
        'a.md',
        'x\r\n- [ ] a 📅 2026-12-31\r\n- E [event:: 2026-12-31]',
      );
      await vault.scan();
      expect(
        await vault.setReminder(vault.todos.single, const DayReminder(0, 540)),
        EditResult.saved,
      );
      expect(
        await vault.setReminder(vault.events.single, const DayReminder(1, 540)),
        EditResult.saved,
      );
      expect(
        files.text('a.md'),
        'x\r\n- [ ] a [remind:: on the day, 09:00] 📅 2026-12-31\r\n'
        '- E [event:: 2026-12-31] [remind:: 1 day before, 09:00]',
      );
      await vault.setReminder(vault.todos.single, null);
      await vault.setReminder(vault.events.single, null);
      expect(
        files.text('a.md'),
        'x\r\n- [ ] a 📅 2026-12-31\r\n- E [event:: 2026-12-31]',
      );
    });

    test('a changed line, a ticked and a repeating todo are left', () async {
      files.put('a.md', '- [ ] a\n- [x] b\n- [ ] c 🔁 every day\n');
      await vault.scan();
      final [a, b, c] = vault.todos;
      files.put('a.md', '- [ ] a2\n- [x] b\n- [ ] c 🔁 every day\n');
      const r = FixedReminder('2026-12-31', 540);
      expect(await vault.setReminder(a, r), EditResult.lineChanged);
      expect(await vault.setReminder(b, r), EditResult.ignored);
      expect(await vault.setReminder(c, r), EditResult.repeats);
      expect(files.writes, 0);
    });
  });
}
