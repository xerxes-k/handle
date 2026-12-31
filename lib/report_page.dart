import 'package:material_ui/material_ui.dart';

import 'android_report.dart';
import 'core/event_line.dart';
import 'core/links.dart';
import 'core/note.dart';
import 'core/report.dart';
import 'strings.dart';

/// Today and the next days at a glance.
class ReportPage extends StatelessWidget {
  const ReportPage({
    required this.days,
    required this.reading,
    required this.changed,
    required this.warnings,
    required this.failed,
    required this.onDay,
    required this.onEvent,
    required this.onRefresh,
    required this.onSettings,
    super.key,
  });

  /// Null until the notes have been read.
  final List<ReportDay>? days;

  /// Whether notes are being read, so what is shown may be old.
  final bool reading;

  /// When a note last changed on this phone.
  final DateTime? changed;
  final List<Widget> warnings;

  /// Whether the notes couldn't be read at all.
  final bool failed;
  final void Function(String date) onDay;
  final void Function(Event event) onEvent;
  final Future<void> Function() onRefresh;
  final VoidCallback onSettings;

  static const _names = 5;

  @override
  Widget build(BuildContext context) {
    final days = this.days;
    return Scaffold(
      appBar: AppBar(
        title: Text(days == null ? S.report : S.reportDay(days.first.date)),
        actions: [
          IconButton(
            tooltip: S.reportSettings,
            onPressed: onSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: days == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: failed
                    ? [
                        const Text(S.scanFailed),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: onRefresh,
                          child: const Text(S.refresh),
                        ),
                      ]
                    : const [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text(S.reading),
                      ],
              ),
            )
          : Column(
              children: [
                SizedBox(
                  height: 4,
                  child: reading ? const LinearProgressIndicator() : null,
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: onRefresh,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
                        ...warnings,
                        _today(context, days.first),
                        const Divider(),
                        for (final day in days.skip(1)) _later(context, day),
                        if (changed != null)
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              S.lastChange(changed!),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _today(BuildContext context, ReportDay day) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _line(
        S.withCount(S.today, day.todos.length),
        () => onDay(day.date),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      for (final (:event, :open) in day.events)
        _line(
          S.reportEvent(event.parsed, open, day.date),
          () => onEvent(event),
        ),
      for (final todo in day.todos.take(_names))
        _line(
          todo.parsed.text.isEmpty ? S.noText : showLinks(todo.parsed.text),
          () => onDay(day.date),
        ),
      if (day.todos.length > _names)
        _line(S.moreTodos(day.todos.length - _names), () => onDay(day.date)),
      if (day.todos.isEmpty && day.events.isEmpty)
        _line(S.nothingToday, () => onDay(day.date)),
    ],
  );

  Widget _later(BuildContext context, ReportDay day) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 16 + MediaQuery.textScalerOf(context).scale(84),
        child: _line(
          S.withCount(
            S.weekday(DateTime.parse(day.date).weekday),
            day.todos.length,
          ),
          () => onDay(day.date),
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (day.events.isEmpty && day.todos.isEmpty)
              _line(S.nothing, () => onDay(day.date)),
            for (final (:event, :open) in day.events)
              _line(
                S.reportEvent(event.parsed, open, day.date),
                () => onEvent(event),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _line(String text, VoidCallback onTap, {TextStyle? style}) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: Text(
            text,
            style: style,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    ),
  );
}

/// Everything on one day of the report.
class DayPage extends StatelessWidget {
  const DayPage({
    required this.date,
    required this.events,
    required this.todos,
    required this.row,
    required this.onEvent,
    super.key,
  });
  final String date;
  final List<({Event event, int open})> events;
  final List<Todo> todos;
  final Widget Function(Todo todo, {required bool first, required bool last})
  row;
  final void Function(Event event) onEvent;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(S.day(date))),
    body: ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: events.isEmpty && todos.isEmpty
          ? 1
          : events.length + todos.length,
      itemBuilder: (_, i) {
        if (events.isEmpty && todos.isEmpty) {
          return const ListTile(title: Text(S.nothingOnDay));
        }
        if (i >= events.length) {
          final at = i - events.length;
          return row(todos[at], first: at == 0, last: at == todos.length - 1);
        }
        final (:event, :open) = events[i];
        return ListTile(
          leading: const Icon(Icons.event),
          title: Text(S.withCount(S.titleOf(event.parsed), open)),
          subtitle: Text(S.when(event.parsed.when)),
          onTap: () => onEvent(event),
        );
      },
    ),
  );
}

/// When the morning notification comes, and what may stop it.
class ReportSettings extends StatelessWidget {
  const ReportSettings({
    required this.state,
    required this.onSet,
    required this.onAllow,
    super.key,
  });

  /// Null if Android didn't answer.
  final ReportState? state;
  final void Function({required bool on, required int minutes}) onSet;
  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) {
    final state = this.state;
    return Scaffold(
      appBar: AppBar(title: const Text(S.reportSettings)),
      body: ListView(
        children: state == null
            ? const [ListTile(title: Text(S.reportFailed))]
            : [
                SwitchListTile(
                  title: const Text(S.dailyReport),
                  subtitle: const Text(S.aboutReport),
                  value: state.on,
                  onChanged: (on) => onSet(on: on, minutes: state.minutes),
                ),
                ListTile(
                  enabled: state.on,
                  title: const Text(S.reportTime),
                  trailing: Text(clock(state.minutes)),
                  onTap: () => _pickTime(context, state),
                ),
                if (state.on && !state.allowed)
                  ListTile(
                    title: const Text(S.notAllowed),
                    trailing: TextButton(
                      onPressed: onAllow,
                      child: const Text(S.allowNotifications),
                    ),
                  ),
                // Reminders depend on these too.
                if (state.restricted) const ListTile(title: Text(S.restricted)),
                ListTile(
                  title: Text(
                    state.samsung ? S.mayMissSamsung : S.mayMiss,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
      ),
    );
  }

  Future<void> _pickTime(BuildContext context, ReportState state) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: state.minutes ~/ 60,
        minute: state.minutes % 60,
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null) return;
    onSet(on: true, minutes: picked.hour * 60 + picked.minute);
  }
}
