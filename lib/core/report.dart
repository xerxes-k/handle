import 'event_line.dart';
import 'links.dart';
import 'note.dart';

/// How many days the report covers, today included.
const reportDays = 5;

/// One day of the report. [todos] are open and due that day. For today,
/// overdue ones follow, the latest first.
typedef ReportDay = ({
  String date,
  List<({Event event, int open})> events,
  List<Todo> todos,
});

/// Today and the days after it. An event over several days is only listed on
/// the first of them. [minute] is the time now, in minutes after midnight.
List<ReportDay> makeReport(
  Iterable<Todo> todos,
  Iterable<Event> events,
  String today, {
  int minute = 0,
}) {
  final days = [for (var i = 0; i < reportDays; i++) daysAfter(today, i)];
  final due = {for (final day in days) day: <Todo>[]};
  final overdue = <Todo>[];
  // How many open todos link to each name, and which, so none counts twice.
  final linked = <String, Set<Todo>>{};
  for (final todo in todos) {
    if (todo.parsed.done) continue;
    final date = todo.parsed.due;
    if (date != null && date.compareTo(today) < 0) overdue.add(todo);
    due[date]?.add(todo);
    if (!todo.raw.contains('[[')) continue;
    for (final name in linksIn(todo.raw)) {
      (linked[name] ??= {}).add(todo);
    }
  }
  final order = {for (final (i, todo) in overdue.indexed) todo: i};
  overdue.sort((a, b) {
    final byDate = b.parsed.due!.compareTo(a.parsed.due!);
    return byDate != 0 ? byDate : order[a]! - order[b]!;
  });
  due[today]!.addAll(overdue);

  final on = {for (final day in days) day: <({Event event, int open})>[]};
  for (final event in events) {
    final when = event.parsed.when;
    final last = when.until ?? when.date;
    if (last.compareTo(today) < 0) continue;
    final running = when.date.compareTo(today) < 0;
    // One that ran past midnight and is over.
    final end = when.end;
    if (running && last == today && end != null && end <= minute) continue;
    on[running ? today : when.date]?.add((
      event: event,
      open: {for (final name in event.parsed.names) ...?linked[name]}.length,
    ));
  }
  int start(Event e) =>
      e.parsed.when.date.compareTo(today) < 0 ? -1 : e.parsed.when.start ?? -1;
  return [
    for (final day in days)
      (
        date: day,
        events: _sorted(on[day]!, (a, b) => start(a.event) - start(b.event)),
        todos: due[day]!,
      ),
  ];
}

/// Keeps the order of equal items.
List<T> _sorted<T>(List<T> items, int Function(T a, T b) compare) {
  final all = items.indexed.toList()
    ..sort((a, b) {
      final by = compare(a.$2, b.$2);
      return by != 0 ? by : a.$1 - b.$1;
    });
  return [for (final (_, item) in all) item];
}
