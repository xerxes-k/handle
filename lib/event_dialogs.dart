import 'package:material_ui/material_ui.dart';

import 'core/links.dart';
import 'core/note.dart';
import 'strings.dart';

/// What the user picked. No [event] means "No event".
typedef EventChoice = ({Event? event});

/// Lists coming events, or any that match what is typed. Null if cancelled.
Future<EventChoice?> showEventPicker(
  BuildContext context, {
  required List<Event> events,
  required String today,
}) => showDialog<EventChoice>(
  context: context,
  builder: (_) => _EventPicker(
    today: today,
    events: [...events]
      ..sort((a, b) {
        final byDate = a.parsed.when.date.compareTo(b.parsed.when.date);
        return byDate != 0
            ? byDate
            : (a.parsed.when.start ?? -1) - (b.parsed.when.start ?? -1);
      }),
  ),
);

class _EventPicker extends StatefulWidget {
  const _EventPicker({required this.events, required this.today});
  final List<Event> events;
  final String today;
  @override
  State<_EventPicker> createState() => _EventPickerState();
}

class _EventPickerState extends State<_EventPicker> {
  String _typed = '';

  @override
  Widget build(BuildContext context) {
    final typed = _typed.trim().toLowerCase();
    final found = [
      for (final e in widget.events)
        if (typed.isEmpty
            ? (e.parsed.when.until ?? e.parsed.when.date).compareTo(
                    widget.today,
                  ) >=
                  0
            : e.parsed.title.toLowerCase().contains(typed))
          e,
    ];
    return AlertDialog(
      title: const Text(S.chooseEvent),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      content: SizedBox(
        width: 400,
        height: 400,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: TextField(
                decoration: const InputDecoration(labelText: S.search),
                onChanged: (text) => setState(() => _typed = text),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: found.length + 1,
                itemBuilder: (context, i) {
                  final event = i == 0 ? null : found[i - 1];
                  final title = event?.parsed.title;
                  return ListTile(
                    title: Text(
                      title == null
                          ? S.noEvent
                          : title.isEmpty
                          ? S.noText
                          : title,
                    ),
                    subtitle: event == null
                        ? null
                        : Text(S.when(event.parsed.when)),
                    onTap: () =>
                        Navigator.pop<EventChoice>(context, (event: event)),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(S.cancel),
        ),
      ],
    );
  }
}

/// Asks what to call [event], so todos can link to it. Null if cancelled.
Future<String?> showNameDialog(
  BuildContext context, {
  required Event event,
  required List<Event> events,
}) => showDialog<String>(
  context: context,
  builder: (_) => _NameDialog(event: event, events: events),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.event, required this.events});
  final Event event;
  final List<Event> events;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  String get _date => widget.event.parsed.when.date;
  late final _name = TextEditingController(
    text: suggestName(widget.event.parsed.title, _date, widget.events),
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = cleanName(_name.text);
    final free = suggestName(name, _date, widget.events);
    return AlertDialog(
      title: const Text(S.nameEvent),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(holdsMore(widget.event.parsed.text) ? S.whyNameToo : S.whyName),
          TextField(
            controller: _name,
            decoration: InputDecoration(
              labelText: S.name,
              errorMaxLines: 3,
              errorText: name == free ? null : S.nameTaken(free),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        if (name != free)
          TextButton(
            onPressed: () => setState(() => _name.text = free),
            child: Text(S.useName(free)),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(S.cancel),
        ),
        FilledButton(
          onPressed: name.isEmpty || name != free
              ? null
              : () => Navigator.pop(context, name),
          child: const Text(S.save),
        ),
      ],
    );
  }
}
