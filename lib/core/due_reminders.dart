import 'dart:convert';

import 'note.dart';
import 'todo_line.dart';

/// What to do about reminders now. Reminders are named by a key: the time, a
/// fingerprint of the line, its number and the note's path.
typedef ReminderCheck = ({
  /// To show now.
  List<({String key, Item item})> show,

  /// Shown in the last days, to keep for the next check.
  List<String> shown,

  /// Still to come, the next one first.
  List<String> plan,

  /// Whether one was due in a note that can't be read now.
  bool lost,
});

/// Finds what is due. One that is up to a day late still counts, for a phone
/// that was off or a note that was synced late. [shown] and [plan] are from the
/// last check. [unreadable] notes keep their place in the plan.
ReminderCheck checkReminders(
  Iterable<Todo> todos,
  Iterable<Event> events,
  DateTime now, {
  Iterable<String> shown = const [],
  Iterable<String> plan = const [],
  Iterable<String> unreadable = const [],
}) {
  final time = _stamp(now);
  String ago(int days) => _stamp(
    DateTime(now.year, now.month, now.day - days, now.hour, now.minute),
  );
  final oldest = ago(1), forget = ago(2);

  // One that was shown "later" than now comes again: the clock was wrong, or it
  // is a new day's 9:00 after flying west.
  final known = [
    for (final key in shown)
      if (_at(key).compareTo(time) <= 0 && _at(key).compareTo(forget) > 0) key,
  ];
  final coming = <String>{}, due = <String, Item>{};
  for (final item in [...todos, ...events]) {
    if (item is Todo && item.parsed.done) continue;
    final at = item.remindAt;
    if (at == null || at.compareTo(oldest) <= 0) continue;
    final key = _key(at, item);
    if (at.compareTo(time) > 0) {
      coming.add(key);
    } else {
      due.putIfAbsent(key, () => item);
    }
  }

  final before = {for (final key in known) _line(key)};
  final show = <({String key, Item item})>[];
  if (due.isNotEmpty) {
    // Shown ones whose line is no longer there. A new line in the same place for
    // the same time is then that one, edited since.
    final paths = {for (final key in known) _path(key)};
    final there = {
      for (final item in [...todos, ...events])
        if (paths.contains(item.path)) '${_print(item)}|${item.path}',
    };
    final edited = <String>{};
    for (final key in known) {
      if (there.contains(
        '${_line(key).substring(_timeLength + 1)}|${_path(key)}',
      )) {
        continue;
      }
      edited.add(_place(key));
    }
    for (final MapEntry(:key, value: item) in due.entries) {
      // Also if it is now in another note.
      if (!before.add(_line(key))) continue;
      known.add(key);
      if (!edited.contains(_place(key))) show.add((key: key, item: item));
    }
  }

  final closed = {...unreadable};
  var lost = false;
  for (final key in plan) {
    if (!closed.contains(_path(key))) continue;
    if (_at(key).compareTo(time) > 0) {
      coming.add(key);
    } else {
      lost = true;
    }
  }
  return (show: show, shown: known, plan: coming.toList()..sort(), lost: lost);
}

/// The item that [key] was made for, ticked or not. Null if it was changed
/// since: another one could look just as much like it.
Item? findReminded(String key, Iterable<Todo> todos, Iterable<Event> events) {
  final all = <Item>[...todos, ...events];
  final here = [
    for (final item in all)
      if (item.path == _path(key)) item,
  ];
  bool same(Item item) => _line(_key(_at(key), item)) == _line(key);
  return here.where(same).firstOrNull ?? all.where(same).firstOrNull;
}

/// `2026-12-29 09:00`, which sorts by time.
String _stamp(DateTime t) =>
    '${isoDate(t)} ${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';

const _timeLength = 16;

String _key(String at, Item item) =>
    '$at|${_print(item)}|${item.line}|${item.path}';
String _at(String key) => key.substring(0, _timeLength);

/// The time and the fingerprint.
String _line(String key) => key.substring(0, key.indexOf('|', _timeLength + 1));

/// The line's number and the path.
String _where(String key) =>
    key.substring(key.indexOf('|', _timeLength + 1) + 1);
String _path(String key) => _where(key).substring(_where(key).indexOf('|') + 1);
String _place(String key) => '${_at(key)}|${_where(key)}';

/// The same whether the todo is ticked or not.
String _print(Item item) =>
    fingerprint(utf8.encode(item is Todo ? item.parsed.asOpen : item.raw))
        .toRadixString(36);
