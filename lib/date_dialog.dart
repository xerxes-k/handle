import 'package:calendar_date_picker2/calendar_date_picker2.dart';
import 'package:material_ui/material_ui.dart';

import 'core/todo_line.dart';
import 'strings.dart';

/// What the user picked. [date] is `YYYY-MM-DD`, or null for "No date".
typedef DateChoice = ({String? date});

/// Opens on this month with [today] selected. Null if cancelled.
Future<DateChoice?> showDateDialog(
  BuildContext context, {
  required DateTime today,
  String? current,
  bool forEvent = false,
}) => showDialog<DateChoice>(
  context: context,
  builder: (_) =>
      _DateDialog(today: today, current: current, forEvent: forEvent),
);

class _DateDialog extends StatefulWidget {
  const _DateDialog({
    required this.today,
    required this.forEvent,
    this.current,
  });

  /// An event always has a date.
  final bool forEvent;
  final DateTime today;
  final String? current;
  @override
  State<_DateDialog> createState() => _DateDialogState();
}

class _DateDialogState extends State<_DateDialog> {
  late DateTime _chosen = DateUtils.dateOnly(widget.today);

  @override
  Widget build(BuildContext context) {
    final current = widget.current;
    return AlertDialog(
      // Always shown, because the chosen day may be in a month out of view.
      title: Text(
        MaterialLocalizations.of(context).formatFullDate(_chosen),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      scrollable: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (current != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  widget.forEvent
                      ? S.currentDay(current)
                      : S.currentDate(current),
                ),
              ),
            CalendarDatePicker2(
              config: CalendarDatePicker2Config(
                currentDate: widget.today,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100, 12, 31),
                firstDayOfWeek: DateTime.monday,
                disableVibration: true,
              ),
              value: [_chosen],
              onValueChanged: (dates) => setState(() => _chosen = dates.first),
            ),
          ],
        ),
      ),
      actions: [
        if (!widget.forEvent)
          TextButton(
            onPressed: () => Navigator.pop<DateChoice>(context, (date: null)),
            child: const Text(S.noDate),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(S.cancel),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop<DateChoice>(context, (date: isoDate(_chosen))),
          child: const Text(S.ok),
        ),
      ],
    );
  }
}
