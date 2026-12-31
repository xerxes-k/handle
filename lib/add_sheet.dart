import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'date_dialog.dart';
import 'strings.dart';

/// Saves a new todo. Gives null if it was saved, or what went wrong.
typedef AddTodo = Future<String?> Function(
  String text,
  String? due,
  String? event,
);

/// Asks for an event. Null if cancelled, and a null name for no event.
typedef PickEvent = Future<({String? name})?> Function();

/// The half-typed todo, in the app's private storage, so it is still there
/// after Android closes the app.
class Draft {
  Draft(this._file);
  final File _file;

  String text = '';
  String? due;

  /// The name of the event it belongs to.
  String? event;

  void load() {
    try {
      final json = jsonDecode(_file.readAsStringSync()) as Map;
      text = json['text'] as String;
      due = json['due'] as String?;
      event = json['event'] as String?;
    } catch (_) {
      text = '';
      due = event = null;
    }
  }

  /// At once, so an older draft can't be saved after a newer one.
  void save() {
    try {
      _file.parent.createSync(recursive: true);
      _file.writeAsStringSync(
        jsonEncode({'text': text, 'due': due, 'event': event}),
      );
    } catch (_) {
      // Typing still works. Only surviving a restart is lost.
    }
  }

  void clear() {
    text = '';
    due = event = null;
    save();
  }
}

class AddSheet extends StatefulWidget {
  const AddSheet({
    required this.draft,
    required this.now,
    required this.onAdd,
    required this.pickEvent,
    super.key,
  });
  final Draft draft;
  final DateTime Function() now;
  final AddTodo onAdd;
  final PickEvent pickEvent;
  @override
  State<AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends State<AddSheet> {
  late final _text = TextEditingController(text: widget.draft.text);
  bool _saving = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final choice = await showDateDialog(
      context,
      today: widget.now(),
      current: widget.draft.due,
    );
    if (choice == null || !mounted) return;
    setState(() => widget.draft.due = choice.date);
    widget.draft.save();
  }

  Future<void> _pickEvent() async {
    final choice = await widget.pickEvent();
    if (choice == null || !mounted) return;
    setState(() => widget.draft.event = choice.name);
    widget.draft.save();
  }

  Future<void> _add() async {
    if (_saving || _text.text.trim().isEmpty) return;
    setState(() {
      _saving = true;
      _problem = null;
    });
    final problem = await widget.onAdd(
      _text.text,
      widget.draft.due,
      widget.draft.event,
    );
    // Even if the sheet was closed meanwhile, or it could be added twice.
    if (problem == null) widget.draft.clear();
    if (!mounted) return;
    if (problem == null) return Navigator.pop(context);
    setState(() {
      _saving = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final due = widget.draft.due;
    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _text,
                autofocus: true,
                enabled: !_saving,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(labelText: S.newTodo),
                onChanged: (text) {
                  setState(() => widget.draft.text = text);
                  widget.draft.save();
                },
                onSubmitted: (_) => _add(),
              ),
              if (_problem != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _problem!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _saving ? null : _pickEvent,
                  icon: const Icon(Icons.link),
                  label: Text(widget.draft.event ?? S.noEvent),
                ),
              ),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: _saving ? null : _pickDate,
                    icon: const Icon(Icons.event),
                    label: Text(due == null ? S.noDate : S.due(due)),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _saving || _text.text.trim().isEmpty
                        ? null
                        : _add,
                    child: const Text(S.add),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
