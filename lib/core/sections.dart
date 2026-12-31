import 'note.dart';

enum Section { overdue, today, upcoming, inbox }

/// Where a todo due on [due] belongs. Both dates are `YYYY-MM-DD`.
Section sectionOf(String? due, String today) {
  if (due == null) return Section.inbox;
  final order = due.compareTo(today);
  if (order == 0) return Section.today;
  return order < 0 ? Section.overdue : Section.upcoming;
}

/// Groups todos by section, earliest date first. Todos with the same date keep
/// their order, by note and then line.
Map<Section, List<Todo>> inSections(Iterable<Todo> todos, String today) {
  final sections = {for (final s in Section.values) s: <Todo>[]};
  for (final t in todos) {
    sections[sectionOf(t.parsed.due, today)]!.add(t);
  }
  for (final list in sections.values) {
    final order = {for (final (i, t) in list.indexed) t: i};
    list.sort((a, b) {
      final byDate = (a.parsed.due ?? '').compareTo(b.parsed.due ?? '');
      return byDate != 0 ? byDate : order[a]!.compareTo(order[b]!);
    });
  }
  return sections;
}
