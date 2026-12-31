import 'package:material_ui/material_ui.dart';

import 'core/note.dart';
import 'strings.dart';

/// One event with its todos and memos, from whichever notes they are in.
class EventPage extends StatelessWidget {
  const EventPage({
    required this.event,
    required this.todos,
    required this.row,
    required this.onEdit,
    required this.onDelete,
    required this.onOpenNote,
    required this.onAddTodo,
    required this.memos,
    required this.memoRow,
    required this.onAddMemo,
    required this.onRemind,
    super.key,
  });

  /// Null if it can no longer be found.
  final Event? event;
  final List<Todo> todos;
  final Widget Function(Todo todo, {required bool first, required bool last})
  row;
  final List<Memo> memos;
  final Widget Function(Memo memo) memoRow;
  final void Function(Event event) onEdit,
      onDelete,
      onOpenNote,
      onAddTodo,
      onAddMemo,
      onRemind;

  @override
  Widget build(BuildContext context) {
    final e = event;
    if (e == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(S.eventGone, textAlign: TextAlign.center),
          ),
        ),
      );
    }
    final text = Theme.of(context).textTheme;
    final odd = e.parsed.oddTime;
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: S.editEvent,
            onPressed: () => onEdit(e),
            icon: const Icon(Icons.edit),
          ),
          IconButton(
            tooltip: S.deleteEvent,
            onPressed: () => onDelete(e),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.parsed.title.isEmpty ? S.noText : e.parsed.title,
                  style: text.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(S.when(e.parsed.when), style: text.bodyLarge),
                if (odd != null) Text(S.oddTime(odd)),
                TextButton.icon(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => onRemind(e),
                  icon: Icon(
                    e.reminder == null
                        ? Icons.notifications_none
                        : Icons.notifications_active,
                  ),
                  label: Text(S.reminderOf(e) ?? S.remindMe),
                ),
                TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => onOpenNote(e),
                  child: Text(e.path),
                ),
              ],
            ),
          ),
          const Divider(),
          ListTile(
            title: Text(S.todos, style: text.titleMedium),
            trailing: TextButton.icon(
              onPressed: () => onAddTodo(e),
              icon: const Icon(Icons.add),
              label: const Text(S.newTodo),
            ),
          ),
          if (todos.isEmpty) const ListTile(title: Text(S.noEventTodos)),
          for (final (i, todo) in todos.indexed)
            row(todo, first: i == 0, last: i == todos.length - 1),
          const SizedBox(height: 8),
          const Divider(),
          ListTile(
            title: Text(S.memos, style: text.titleMedium),
            trailing: TextButton.icon(
              onPressed: () => onAddMemo(e),
              icon: const Icon(Icons.add),
              label: const Text(S.newMemo),
            ),
          ),
          if (memos.isEmpty) const ListTile(title: Text(S.noEventMemos)),
          for (final memo in memos) memoRow(memo),
        ],
      ),
    );
  }
}
