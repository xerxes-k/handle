import 'package:material_ui/material_ui.dart';

import 'core/event_line.dart';
import 'core/reminder.dart';
import 'core/todo_line.dart';
import 'date_dialog.dart';
import 'strings.dart';

/// What the user picked. No [reminder] means "No reminder".
typedef ReminderChoice = ({Reminder? reminder});

/// Asks when to remind of something that is at [when], if it has a date. Null
/// if cancelled.
Future<ReminderChoice?> showReminderDialog(
  BuildContext context, {
  required DateTime Function() now,
  required When? when,
  Reminder? current,
  bool canRemove = false,
}) async {
  final choice = await showDialog<Object>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text(S.remindMe),
      children: [
        for (final r in _choices(when))
          ListTile(
            title: Text(S.reminder(r)),
            subtitle: Text(
              _over(r.at(when)!, now()) ? S.timeOver : S.at(r.at(when)!),
            ),
            selected: r == current,
            enabled: !_over(r.at(when)!, now()),
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            onTap: () => Navigator.pop(context, (reminder: r)),
          ),
        ListTile(
          title: const Text(S.otherTime),
          subtitle: current == null || _choices(when).contains(current)
              ? null
              : Text(S.nowReminder(current)),
          selected: current != null && !_choices(when).contains(current),
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          onTap: () => Navigator.pop(context, S.otherTime),
        ),
        if (canRemove)
          ListTile(
            title: const Text(S.noReminder),
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            onTap: () => Navigator.pop(context, (reminder: null)),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text(S.cancel),
            ),
          ),
        ),
      ],
    ),
  );
  if (choice is ReminderChoice) return choice;
  if (choice == null || !context.mounted) return null;

  final old = current is FixedReminder ? current : null;
  final day = await showDateDialog(
    context,
    today: now(),
    current: old?.date,
    forEvent: true,
  );
  final date = day?.date;
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(
      hour: (old?.time ?? 540) ~/ 60,
      minute: (old?.time ?? 540) % 60,
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
  if (time == null) return null;
  final picked = FixedReminder(date, time.hour * 60 + time.minute);
  if (!_over(picked.mark, now())) return (reminder: picked);
  if (context.mounted) {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(S.timeOver),
        content: Text(S.pickLater(picked.mark)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(S.ok),
          ),
        ],
      ),
    );
  }
  return null;
}

List<Reminder> _choices(When? when) => when == null
    ? const []
    : when.start == null
    ? const [DayReminder(0, 540), DayReminder(1, 540)]
    : const [
        StartReminder(0),
        StartReminder(10),
        StartReminder(60),
        StartReminder(24 * 60),
      ];

bool _over(String at, DateTime now) =>
    at.compareTo('${isoDate(now)} ${clock(now.hour * 60 + now.minute)}') <= 0;
