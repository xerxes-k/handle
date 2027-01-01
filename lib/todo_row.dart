import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'core/note.dart';
import 'strings.dart';

/// A todo in a list: always two lines, whatever is in it. What doesn't fit ends
/// in "…" and can be read in [TodoDetails].
class TodoRow extends StatelessWidget {
  const TodoRow({
    required this.todo,
    required this.title,
    required this.events,
    required this.today,
    required this.first,
    required this.last,
    required this.onTap,
    required this.onTick,
    required this.onRemind,
    super.key,
  });
  final Todo todo;

  /// What to show as its text.
  final String title;

  /// Those it belongs to.
  final List<Event> events;

  /// `YYYY-MM-DD`.
  final String today;

  /// Its place in a group, which has rounder corners at the ends.
  final bool first, last;
  final VoidCallback onTap, onTick, onRemind;

  /// Keeps lines the same height in any script, also with emoji.
  static StrutStyle _strut(TextStyle style) =>
      StrutStyle.fromTextStyle(style, forceStrutHeight: true);

  @override
  Widget build(BuildContext context) {
    final t = todo.parsed;
    final theme = Theme.of(context), colors = theme.colorScheme;
    final large = theme.textTheme.bodyLarge!.copyWith(
      fontWeight: FontWeight.w500,
      color: t.done ? colors.onSurfaceVariant : colors.onSurface,
      decoration: t.done ? TextDecoration.lineThrough : null,
    );
    final small = theme.textTheme.bodyMedium!.copyWith(
      color: colors.onSurfaceVariant,
    );
    final due = t.due;
    final overdue = !t.done && due != null && due.compareTo(today) < 0;
    final noReminder =
        !t.done &&
        (todo.oddReminder != null ||
            todo.reminder != null && todo.remindAt == null);
    final date = due == null ? S.noDate : S.shortDay(due, today);
    final alert = [
      if (overdue) S.overdue(date),
      if (noReminder) S.reminderProblem,
    ].join(' · ');
    final rest = [
      if (!overdue) date,
      if (t.repeats) S.repeats,
      // First, as the title doesn't name them.
      for (final e in events) S.titleOf(e.parsed),
      todo.path.split('/').last,
    ].join(' · ');
    const round = Radius.circular(18), square = Radius.circular(5);
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, last ? 0 : 3),
      child: Material(
        color: colors.surfaceContainerHigh,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.vertical(
          top: first ? round : square,
          bottom: last ? round : square,
        ),
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
              child: Row(
                children: [
                  // On its own for screen readers, or a repeating todo would sound
                  // as if it couldn't be opened.
                  Semantics(
                    container: true,
                    child: Checkbox(
                      value: t.done,
                      onChanged: t.repeats ? null : (_) => onTick(),
                      semanticLabel: title,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: large,
                          strutStyle: _strut(large),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            if (alert.isNotEmpty) ...[
                              Icon(
                                Icons.warning_amber_rounded,
                                size: 16,
                                color: colors.error,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    if (alert.isNotEmpty)
                                      TextSpan(
                                        text: alert,
                                        style: TextStyle(
                                          color: colors.error,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    if (alert.isNotEmpty)
                                      const TextSpan(text: ' · '),
                                    TextSpan(text: rest),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: small,
                                strutStyle: _strut(small),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (t.done || t.repeats)
                    const SizedBox(width: 48)
                  else
                    IconButton(
                      tooltip: S.remindMe,
                      onPressed: onRemind,
                      icon: Icon(
                        todo.reminder == null
                            ? Icons.notifications_none
                            : Icons.notifications_active,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An event that a todo belongs to. [name] is the link that can be changed: null
/// if they only share a person or a place. [here] is the one whose page is open.
typedef TodoEvent = ({Event event, String? name, bool here});

/// Everything about a todo in full, and what can be done with it.
class TodoDetails extends StatelessWidget {
  const TodoDetails({
    required this.todo,
    required this.title,
    required this.events,
    required this.onDate,
    required this.onRemind,
    required this.onNote,
    required this.onEvent,
    required this.onLink,
    this.onTick,
    super.key,
  });
  final Todo todo;

  /// What to show as its text.
  final String title;

  /// Those it belongs to.
  final List<TodoEvent> events;
  final VoidCallback onDate, onRemind, onNote;
  final void Function(Event event) onEvent;

  /// Changes the event with this name, or adds one.
  final void Function(String? name) onLink;

  /// Shows a checkbox if given.
  final VoidCallback? onTick;

  @override
  Widget build(BuildContext context) {
    final t = todo.parsed, tick = onTick;
    final fixed = t.done || t.repeats;
    final reminder = S.reminderOf(todo);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: tick == null
              ? null
              : Checkbox(
                  value: t.done,
                  onChanged: t.repeats ? null : (_) => tick(),
                ),
          title: Text(title, style: Theme.of(context).textTheme.titleLarge),
          subtitle: t.repeats ? const Text(S.repeating) : null,
        ),
        ListTile(
          leading: const Icon(Icons.event),
          title: Text(fixed ? S.date : S.changeDate),
          subtitle: Text(t.due == null ? S.noDate : S.due(t.due!)),
          onTap: fixed ? null : onDate,
        ),
        if (!t.done && (!t.repeats || reminder != null))
          ListTile(
            leading: Icon(
              todo.reminder == null
                  ? Icons.notifications_none
                  : Icons.notifications_active,
            ),
            title: Text(fixed ? S.reminderLabel : S.remindMe),
            subtitle: Text(reminder ?? S.noReminder),
            onTap: fixed ? null : onRemind,
          ),
        if (!fixed && events.every((e) => e.name == null))
          ListTile(
            leading: const Icon(Icons.link),
            title: const Text(S.linkEvent),
            subtitle: const Text(S.noEvent),
            onTap: () => onLink(null),
          ),
        for (final (:event, :name, :here) in events)
          if (!fixed && name != null)
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text(S.changeEvent),
              subtitle: Text(S.titleOf(event.parsed)),
              onTap: () => onLink(name),
              trailing: here
                  ? null
                  : IconButton(
                      tooltip: S.openEvent,
                      onPressed: () => onEvent(event),
                      icon: const Icon(Icons.chevron_right),
                    ),
            )
          else
            ListTile(
              leading: const Icon(Icons.link),
              title: Text(here ? S.event : S.openEvent),
              subtitle: Text(S.titleOf(event.parsed)),
              onTap: here ? null : () => onEvent(event),
            ),
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: const Text(S.openNote),
          subtitle: Text(todo.path),
          onTap: onNote,
        ),
      ],
    );
  }
}

/// Keeps a panel open when the tap that opened it was a double tap: the second
/// one lands beside the panel, which would close it.
class IgnoreDoubleTap extends StatefulWidget {
  const IgnoreDoubleTap({required this.child, super.key});
  final Widget child;
  @override
  State<IgnoreDoubleTap> createState() => _IgnoreDoubleTapState();
}

class _IgnoreDoubleTapState extends State<IgnoreDoubleTap> {
  bool _canClose = false;
  late final _timer = Timer(
    const Duration(milliseconds: 400),
    () => setState(() => _canClose = true),
  );

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: _canClose, child: widget.child);
}
