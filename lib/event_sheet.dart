import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'core/event_line.dart';
import 'date_dialog.dart';
import 'strings.dart';

/// Saves an event. Gives null if it was saved, or what went wrong.
typedef SaveEvent = Future<String?> Function(String text, When when);

/// What is in the event form. A new event is also kept in the app's private
/// storage, so it is still there after Android closes the app.
class EventDraft {
  EventDraft(this._file);
  EventDraft.of(this.text, When when) : _file = null {
    _set(when);
  }
  final File? _file;

  String text = '';
  String date = '', last = '';
  bool allDay = false;
  int start = 540;
  int? end = 600;

  void _set(When when) {
    date = when.date;
    last = when.until ?? when.date;
    allDay = when.start == null;
    start = when.start ?? 540;
    end = allDay ? 600 : when.end;
  }

  /// Null if it ends before it starts.
  When? get when {
    if (last.compareTo(date) < 0) return null;
    final until = last == date ? null : last;
    if (allDay) return (date: date, until: until, start: null, end: null);
    if (until == null && (end ?? start) < start) return null;
    return (date: date, until: until, start: start, end: end);
  }

  /// Starts a new event at [when]. One that is half typed keeps its own time,
  /// unless [move] is set.
  void begin(When when, {bool move = false}) {
    try {
      final json = jsonDecode(_file!.readAsStringSync()) as Map;
      text = json['text'] as String;
      date = json['date'] as String;
      last = json['last'] as String;
      allDay = json['allDay'] as bool;
      start = json['start'] as int;
      end = json['end'] as int?;
    } catch (_) {
      text = '';
    }
    if (move || text.trim().isEmpty) _set(when);
  }

  /// At once, so an older draft can't be saved after a newer one.
  void save() {
    try {
      _file?.parent.createSync(recursive: true);
      _file?.writeAsStringSync(
        jsonEncode({
          'text': text,
          'date': date,
          'last': last,
          'allDay': allDay,
          'start': start,
          'end': end,
        }),
      );
    } catch (_) {
      // Typing still works. Only surviving a restart is lost.
    }
  }

  void clear() {
    text = '';
    save();
  }
}

class EventSheet extends StatefulWidget {
  const EventSheet({
    required this.title,
    required this.draft,
    required this.now,
    required this.onSave,
    this.oddTime,
    this.suggest,
    super.key,
  });
  final String title;
  final EventDraft draft;
  final DateTime Function() now;
  final SaveEvent onSave;

  /// A time in the note that Handle can't read.
  final String? oddTime;

  /// A free name to use instead, if the typed one is taken.
  final String? Function(String text, String date)? suggest;
  @override
  State<EventSheet> createState() => _EventSheetState();
}

class _EventSheetState extends State<EventSheet> {
  late final _text = TextEditingController(text: widget.draft.text);
  EventDraft get _draft => widget.draft;
  bool _saving = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _change(void Function() change) {
    setState(() {
      change();
      _problem = null;
    });
    _draft.save();
  }

  Future<void> _pickDate({required bool first}) async {
    final choice = await showDateDialog(
      context,
      today: widget.now(),
      current: first ? _draft.date : _draft.last,
      forEvent: true,
    );
    final date = choice?.date;
    if (date == null || !mounted) return;
    _change(() {
      if (!first) {
        _draft.last = date;
        return;
      }
      // Moving the start moves the end along.
      final days = DateTime.parse('${_draft.last}T00:00:00Z')
          .difference(DateTime.parse('${_draft.date}T00:00:00Z'))
          .inDays;
      _draft.date = date;
      _draft.last = daysAfter(date, days < 0 ? 0 : days);
    });
  }

  Future<void> _pickTime({required bool first}) async {
    final now = (first ? _draft.start : _draft.end ?? _draft.start) % 1440;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: now ~/ 60, minute: now % 60),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    final minutes = picked.hour * 60 + picked.minute;
    _change(() {
      if (!first) {
        _draft.end = minutes;
        return;
      }
      // Moving the start moves the end along, but not past midnight.
      final end = _draft.end;
      if (end != null && _draft.last == _draft.date) {
        final length = end - _draft.start;
        _draft.end = (minutes + (length < 0 ? 0 : length)).clamp(0, 1440);
      }
      _draft.start = minutes;
    });
  }

  Future<void> _save() async {
    final when = _draft.when;
    if (_saving || when == null || _text.text.trim().isEmpty) return;
    final free = widget.suggest?.call(_text.text, when.date);
    if (free != null) return setState(() => _problem = S.nameTaken(free));
    setState(() {
      _saving = true;
      _problem = null;
    });
    final problem = await widget.onSave(_text.text, when);
    // Even if the sheet was closed meanwhile, or it could be added twice.
    if (problem == null) _draft.clear();
    if (!mounted) return;
    if (problem == null) return Navigator.pop(context);
    setState(() {
      _saving = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final backwards = _draft.when == null;
    final problem = backwards ? S.endsBeforeStart : _problem;
    final free = _problem == null
        ? null
        : widget.suggest?.call(_text.text, _draft.date);
    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        child: SingleChildScrollView(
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
                autofocus: _text.text.isEmpty,
                enabled: !_saving,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(labelText: widget.title),
                onChanged: (text) => _change(() => _draft.text = text),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(S.allDay),
                subtitle: widget.oddTime == null
                    ? null
                    : Text(S.oddTime(widget.oddTime!)),
                value: _draft.allDay,
                onChanged: _saving
                    ? null
                    : (on) => _change(() => _draft.allDay = on),
              ),
              _row(S.starts, first: true),
              _row(S.ends, first: false),
              if (problem != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    problem,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (free != null)
                    TextButton(
                      onPressed: () => _change(() {
                        _text.text = _draft.text = '[[$free]]';
                      }),
                      child: Text(S.useName(free)),
                    ),
                  FilledButton(
                    onPressed: _saving || backwards || _text.text.trim().isEmpty
                        ? null
                        : _save,
                    child: const Text(S.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, {required bool first}) {
    final time = first ? _draft.start : _draft.end;
    return Row(
      children: [
        SizedBox(
          width: MediaQuery.textScalerOf(context).scale(48) + 8,
          child: Text(label),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _saving ? null : () => _pickDate(first: first),
              child: Text(S.day(first ? _draft.date : _draft.last)),
            ),
          ),
        ),
        if (!_draft.allDay)
          TextButton(
            onPressed: _saving ? null : () => _pickTime(first: first),
            child: Text(time == null ? S.noEndTime : clock(time)),
          ),
      ],
    );
  }
}
