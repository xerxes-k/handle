import 'package:material_ui/material_ui.dart';

import 'add_sheet.dart';
import 'core/memo_lines.dart';
import 'strings.dart';

/// Saves a memo. Gives null if it was saved, or what went wrong.
typedef SaveMemo = Future<String?> Function(String text);

/// Asks for a note or an event. Gives a `[[link]]`, or null if cancelled.
typedef PickLink = Future<String?> Function();

class MemoSheet extends StatefulWidget {
  const MemoSheet({
    required this.title,
    required this.text,
    required this.onSave,
    required this.pickLink,
    this.draft,
    super.key,
  });
  final String title;
  final String text;

  /// Where a new memo is kept while it is half typed.
  final Draft? draft;
  final SaveMemo onSave;
  final PickLink pickLink;
  @override
  State<MemoSheet> createState() => _MemoSheetState();
}

class _MemoSheetState extends State<MemoSheet> {
  late final _text = TextEditingController(text: widget.text)
    // Before a link or a block ID that is already there.
    ..selection = TextSelection.collapsed(
      offset: widget.text.startsWith(' [[')
          ? 0
          : MemoLines.beforeId(widget.text),
    );
  bool _saving = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _changed() {
    setState(() => _problem = null);
    widget.draft
      ?..text = _text.text
      ..save();
  }

  Future<void> _link() async {
    final link = await widget.pickLink();
    if (link == null || !mounted) return;
    final text = _text.text;
    final at = _text.selection.isValid ? _text.selection.end : text.length;
    final before = text.substring(0, at), after = text.substring(at);
    final spaced = before.isEmpty || before.trimRight() != before;
    final added = '$before${spaced ? '' : ' '}$link';
    final joins = after.isNotEmpty && after.trimLeft() == after;
    _text.value = TextEditingValue(
      text: '$added${joins ? ' ' : ''}$after',
      selection: TextSelection.collapsed(offset: added.length),
    );
    _changed();
  }

  Future<void> _save() async {
    if (_saving || _text.text.trim().isEmpty) return;
    setState(() {
      _saving = true;
      _problem = null;
    });
    final problem = await widget.onSave(_text.text);
    // Even if the sheet was closed meanwhile, or it could be added twice.
    if (problem == null) widget.draft?.clear();
    if (!mounted) return;
    if (problem == null) return Navigator.pop(context);
    setState(() {
      _saving = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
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
              // Shrinks when the keyboard leaves little room.
              Flexible(
                child: TextField(
                  controller: _text,
                  autofocus: true,
                  enabled: !_saving,
                  minLines: 3,
                  maxLines: 12,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(labelText: widget.title),
                  onChanged: (_) => _changed(),
                ),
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
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: _saving ? null : _link,
                    icon: const Icon(Icons.add_link),
                    label: const Text(S.link),
                  ),
                  FilledButton(
                    onPressed: _saving || _text.text.trim().isEmpty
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
}
