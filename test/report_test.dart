import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:handle/core/note.dart';
import 'package:handle/core/report.dart';
import 'package:handle/strings.dart';

/// A Wednesday.
const today = '2026-12-30';

/// Each day as the page words it.
List<(String, List<String>, List<String>)> report(
  String text, {
  int minute = 0,
}) {
  final note = Note.parse('n.md', utf8.encode(text));
  return [
    for (final d in makeReport(note.todos, note.events, today, minute: minute))
      (
        S.weekday(DateTime.parse(d.date).weekday),
        [
          for (final e in d.events)
            S.reportEvent(e.event.parsed, e.open, d.date),
        ],
        [for (final t in d.todos) t.parsed.text],
      ),
  ];
}

void main() {
  test('today and the next four days, over a new year', () {
    expect(
      [for (final d in report('')) d.$1],
      [
        'Wed', 'Thu', 'Fri', 'Sat', 'Sun', //
      ],
    );
    expect(
      [for (final d in makeReport([], [], today)) d.date].last,
      '2027-01-03',
    );
  });
  test('todos are on their day, and overdue ones under today', () {
    final days = report(
      '- [ ] old 📅 2026-01-05\n- [ ] late 📅 2026-12-29\n'
      '- [ ] now 📅 2026-12-30\n- [ ] sun 📅 2027-01-03\n'
      '- [ ] beyond 📅 2027-01-04\n- [ ] undated\n'
      '- [x] done 📅 2026-12-30\n- [ ] late 2 📅 2026-12-29\n',
    );
    expect(days[0].$3, ['now', 'late', 'late 2', 'old']);
    expect(days[4].$3, ['sun']);
    expect([for (final d in days) d.$3.length], [4, 0, 0, 0, 1]);
  });
  test('events count their open todos once, whenever those are due', () {
    final days = report(
      '- [[ALM]] with [[Kim]] [event:: 2026-12-30] [time:: 14:00-15:00]\n'
      '- [ ] a [[ALM]] [[Kim]]\n- [ ] b [[x/alm|m]] 📅 2027-05-01\n'
      '- [x] c [[ALM]]\n- [ ] d [[other]]\n'
      '- Offsite [event:: 2026-12-30]\n- Early [event:: 2026-12-30] [time:: 9:00]\n',
    );
    expect(days[0].$2, ['Offsite', '09:00 Early', '14:00 ALM with Kim <2>']);
  });
  test('an event over several days is listed once, with its last day', () {
    final days = report(
      '- Jeju [event:: 2027-01-02] [end:: 2027-01-04]\n'
      '- Fair [event:: 2026-12-28] [end:: 2026-12-31]\n'
      '- Long [event:: 2026-12-31] [end:: 2027-01-20]\n'
      '- Last [event:: 2026-12-29] [end:: 2026-12-30]\n'
      '- Over [event:: 2026-12-20] [end:: 2026-12-29]\n'
      '- Next [event:: 2027-01-04]\n',
    );
    expect(days[0].$2, ['Fair, until Thu', 'Last']);
    expect(days[1].$2, ['Long, until 20 Jan']);
    expect(days[3].$2, ['Jeju, until Mon']);
    expect(days[4].$2, isEmpty);
  });
  test('an event past midnight is not a longer one, and ends', () {
    const party =
        '- Party [event:: 2026-12-29] [end:: 2026-12-30] [time:: 22:00-01:00]\n'
        '- Ball [event:: 2026-12-31] [time:: 22:00-01:00]\n';
    expect(report(party, minute: 420)[0].$2, isEmpty);
    expect(report(party, minute: 30)[0].$2, ['Party']);
    expect(report(party)[1].$2, ['22:00 Ball']);
  });
}
