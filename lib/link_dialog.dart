import 'package:material_ui/material_ui.dart';

import 'core/links.dart';
import 'core/note.dart';
import 'strings.dart';

/// What the user picked: an event, or a note's link.
typedef LinkChoice = ({Event? event, String? link});

/// Lists coming events and all notes, or any that match what is typed. Null if
/// cancelled.
Future<LinkChoice?> showLinkPicker(
  BuildContext context, {
  required List<Event> events,
  required Iterable<String> paths,
  required String today,
}) => showDialog<LinkChoice>(
  context: context,
  builder: (_) => _LinkPicker(
    today: today,
    events: [...events]
      ..sort((a, b) => a.parsed.when.date.compareTo(b.parsed.when.date)),
    notes: linkable(paths),
  ),
);

class _LinkPicker extends StatefulWidget {
  const _LinkPicker({
    required this.events,
    required this.notes,
    required this.today,
  });
  final List<Event> events;
  final List<({String path, String link})> notes;
  final String today;
  @override
  State<_LinkPicker> createState() => _LinkPickerState();
}

class _LinkPickerState extends State<_LinkPicker> {
  String _typed = '';

  @override
  Widget build(BuildContext context) {
    final typed = _typed.trim().toLowerCase();
    final events = [
      for (final e in widget.events)
        if (typed.isEmpty
            ? (e.parsed.when.until ?? e.parsed.when.date).compareTo(
                    widget.today,
                  ) >=
                  0
            : e.parsed.title.toLowerCase().contains(typed))
          e,
    ];
    final notes = [
      for (final n in widget.notes)
        if (n.path.toLowerCase().contains(typed)) n,
    ];
    return AlertDialog(
      title: const Text(S.chooseLink),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      content: SizedBox(
        width: 400,
        height: 400,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: TextField(
                decoration: const InputDecoration(labelText: S.searchLinks),
                onChanged: (text) => setState(() => _typed = text),
              ),
            ),
            Expanded(
              child: events.isEmpty && notes.isEmpty
                  ? const Center(child: Text(S.nothingFound))
                  : ListView.builder(
                      itemCount: events.length + notes.length,
                      itemBuilder: (context, i) => i < events.length
                          ? _event(events[i])
                          : _note(notes[i - events.length]),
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

  Widget _event(Event event) => ListTile(
    leading: const Icon(Icons.event),
    title: Text(event.parsed.title.isEmpty ? S.noText : event.parsed.title),
    subtitle: Text(S.when(event.parsed.when)),
    onTap: () => Navigator.pop<LinkChoice>(context, (event: event, link: null)),
  );

  Widget _note(({String path, String link}) note) => ListTile(
    leading: const Icon(Icons.description_outlined),
    title: Text(noteName(note.path)),
    subtitle: note.path.contains('/') ? Text(note.path) : null,
    onTap: () =>
        Navigator.pop<LinkChoice>(context, (event: null, link: note.link)),
  );
}
