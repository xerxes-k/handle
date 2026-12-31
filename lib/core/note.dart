import 'dart:convert';
import 'dart:typed_data';

import 'event_line.dart';
import 'memo_lines.dart';
import 'reminder.dart';
import 'todo_line.dart';

/// The only note with memos, at the top of the vault, in small letters.
const memoNote = '_memo_fromhandle.md';

/// The note is not valid UTF-8, so Handle won't touch it.
class NotUtf8 implements Exception {
  const NotUtf8();
}

/// A line Handle can change, and where it was when the note was read.
sealed class Item {
  const Item(this.path, this.line, this.noteHash, this.hasTwin);
  final String path;

  /// Line number, from 0.
  final int line;

  /// Fingerprint of the whole note this was read from.
  final int noteHash;

  /// Whether the note had another item with exactly this text.
  final bool hasTwin;

  String get raw;

  /// Its own date, which most reminders count from.
  When? get when => null;
  Reminder? get reminder => null;

  /// A reminder that Handle can't read.
  String? get oddReminder => null;

  /// The local time to remind at, as `2026-12-29 09:00`.
  String? get remindAt => reminder?.at(when);
}

class Todo extends Item {
  const Todo(
    super.path,
    super.line,
    this.parsed,
    super.noteHash,
    super.hasTwin,
  );
  final TodoLine parsed;
  @override
  String get raw => parsed.raw;
  @override
  When? get when => parsed.due == null
      ? null
      : (date: parsed.due!, until: null, start: null, end: null);
  @override
  Reminder? get reminder => parsed.reminder;
  @override
  String? get oddReminder => parsed.oddReminder;
}

class Event extends Item {
  const Event(
    super.path,
    super.line,
    this.parsed,
    super.noteHash,
    super.hasTwin,
  );
  final EventLine parsed;
  @override
  String get raw => parsed.raw;
  @override
  When get when => parsed.when;
  @override
  Reminder? get reminder => parsed.reminder;
  @override
  String? get oddReminder => parsed.oddReminder;
}

/// A list item in [memoNote] with everything below that belongs to it.
class Memo extends Item {
  Memo(super.path, super.line, this.parsed, super.noteHash, super.hasTwin);
  final MemoLines parsed;
  String get text => parsed.text;
  @override
  late final String raw = parsed.raw.join('\n');
}

/// One note, split so that changing a line leaves every other byte alone.
class Note {
  Note._(this.path, this.hash, this._bom, this._text, this._starts, this._ends);

  factory Note.parse(String path, Uint8List bytes) {
    final bom = _hasBom(bytes);
    final body = bom ? Uint8List.sublistView(bytes, 3) : bytes;
    final String text;
    try {
      text = utf8.decode(body);
    } on FormatException {
      throw const NotUtf8();
    }
    // Decoding drops a second byte order mark. Refuse rather than lose bytes.
    if (_hasBom(body)) throw const NotUtf8();

    final starts = <int>[], ends = <int>[];
    var start = 0;
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c != 10 && c != 13) continue;
      starts.add(start);
      ends.add(i);
      if (c == 13 && i + 1 < text.length && text.codeUnitAt(i + 1) == 10) i++;
      start = i + 1;
    }
    starts.add(start);
    ends.add(text.length);
    return Note._(path, fingerprint(bytes), bom, text, starts, ends);
  }

  final String path;
  final int hash;
  final bool _bom;
  final String _text;
  final List<int> _starts, _ends;

  late final (List<Todo>, List<Event>, List<Memo>) _items = _findItems();
  List<Todo> get todos => _items.$1;
  List<Event> get events => _items.$2;

  /// Empty in every note but [memoNote].
  List<Memo> get memos => _items.$3;

  int get lineCount => _starts.length;

  String _line(int i) => _text.substring(_starts[i], _ends[i]);

  /// The note's bytes with one line replaced.
  Uint8List replaceLine(int line, String replacement) {
    final text = _text.replaceRange(_starts[line], _ends[line], replacement);
    return _encode(text);
  }

  /// The note's bytes without one list item, or null if lines below belong to
  /// it, or would join the line above.
  Uint8List? removeLine(int line) {
    if (_hasLinesBelow(line)) return null;
    return replaceLines(line, 1, const []);
  }

  /// The note's bytes with [count] lines from [line] on replaced. New line
  /// endings are in the note's own style.
  Uint8List replaceLines(int line, int count, List<String> lines) {
    final next = line + count;
    final int from, to;
    var text = lines.join(_newline);
    if (count > 0 && lines.isNotEmpty) {
      (from, to) = (_starts[line], _ends[next - 1]);
    } else if (count > 0) {
      // A note without a final line ending stays without one.
      final last = next == _starts.length;
      from = last && line > 0 ? _ends[line - 1] : _starts[line];
      to = last ? _text.length : _starts[next];
    } else {
      if (lines.isEmpty) return _encode(_text);
      from = to = _ends[line - 1];
      text = '$_newline$text';
    }
    return _encode(_text.replaceRange(from, to, text));
  }

  /// The first line ending in the note.
  String get _newline =>
      _starts.length > 1 ? _text.substring(_ends[0], _starts[1]) : '\n';

  static final _standsAlone = RegExp(r'#{1,6}(?:[ \t]|$)|`{3,}|~{3,}');

  bool _hasLinesBelow(int line) {
    (int, int, int) measure(String lead) {
      final quote = lead.lastIndexOf('>');
      return (
        '>'.allMatches(lead).length,
        _columns(lead, quote + 1, quote < 0 ? 0 : -1),
        lead.length,
      );
    }

    final (depth, column, _) = measure(_indent.matchAsPrefix(_line(line))![0]!);
    for (var i = line + 1; i < _starts.length; i++) {
      final below = _line(i);
      final lead = _indent.matchAsPrefix(below)![0]!;
      if (lead.length == below.length) continue;
      final (belowDepth, belowColumn, at) = measure(lead);
      if (belowDepth > depth) {
        // A quote of its own, unless it is indented into this item.
        return depth > 0 || _columns(lead, 0, 0) > column && lead[0] != '>';
      }
      if (belowDepth == depth && belowColumn > column) return true;
      // Only text straight below can run on from this item.
      return i == line + 1 &&
          _listMark.matchAsPrefix(below, at) == null &&
          _standsAlone.matchAsPrefix(below, at) == null;
    }
    return false;
  }

  Uint8List _encode(String text) {
    final body = utf8.encode(text);
    if (!_bom) return body;
    return Uint8List(body.length + 3)
      ..setAll(0, const [0xEF, 0xBB, 0xBF])
      ..setAll(3, body);
  }

  /// The note's bytes with [lines] added at the end, in the note's own style.
  Uint8List appendLines(List<String> lines) {
    final newline = _newline, line = lines.join(newline);
    if (_text.isEmpty) return _encode('$line$newline');
    // Only the very last line can lack a line ending. Leave it lacking.
    final endsWithBreak = _starts.last == _text.length;
    return _encode(
      endsWithBreak ? '$_text$line$newline' : '$_text$newline$line',
    );
  }

  static final _indent = RegExp(r'[\s>]*');
  static final _listMark = RegExp(r'(?:[-*+]|\d{1,9}[.)])(?=[ \t]|$)');
  static final _spaces = RegExp(r'[ \t]*');
  static final _fence = RegExp(r'`{3,}(?=[^`]*$)|~{3,}');
  static final _fenceEnd = RegExp(r'(`{3,}|~{3,})\s*$');

  (List<Todo>, List<Event>, List<Memo>) _findItems() {
    final todos = <(int, TodoLine)>[];
    final events = <(int, EventLine)>[];
    final count = <String, int>{};
    // The open code block: its marks, quote depth and list indentation.
    String? fence;
    var fenceDepth = 0, fenceInside = 0;
    // Where the text of each list item we are inside starts, outermost first.
    var items = <int>[];
    // The list around a quote that started inside a list item, and its depth.
    (int, List<int>)? around;
    var depth = 0;
    final memos = path.toLowerCase() == memoNote ? _MemoFinder() : null;

    for (var i = _afterProperties(); i < _starts.length; i++) {
      final line = _line(i);
      final lead = _indent.matchAsPrefix(line)![0]!;
      final quote = lead.lastIndexOf('>');
      var lineDepth = quote < 0 ? 0 : '>'.allMatches(lead).length;
      final blank = lead.length == line.length;
      // Columns after the quote marks, one of which may be followed by a space.
      var column = _columns(lead, quote + 1, quote < 0 ? 0 : -1);

      if (fence != null) {
        final end = _fenceEnd.matchAsPrefix(line, lead.length)?[1];
        final closes = end != null && end.startsWith(fence);
        // A code block ends with the quote or list item it is in.
        final inside =
            lineDepth >= fenceDepth && (blank || column >= fenceInside);
        if (inside) {
          if (closes && column < fenceInside + 4) fence = null;
          memos?.code(i);
          continue;
        }
        fence = null;
        // Meant as the end, though not indented like the start.
        if (closes && lineDepth >= fenceDepth) {
          memos?.code(i);
          continue;
        }
      }
      memos?.see(i, line);
      if (blank) continue;

      if (lineDepth != depth) {
        items = around != null && around.$1 == lineDepth ? around.$2 : [];
        around = null;
      }
      depth = lineDepth;
      while (items.isNotEmpty && items.last > column) {
        items.removeLast();
      }
      var at = lead.length;
      for (
        var mark = _listMark.matchAsPrefix(line, at);
        mark != null;
        mark = _listMark.matchAsPrefix(line, at)
      ) {
        final gap = _spaces.matchAsPrefix(line, mark.end)!;
        final afterMark = column + mark.end - mark.start;
        column = _columns(gap[0]!, 0, afterMark);
        at = gap.end;
        items.add(column - afterMark > 4 ? afterMark + 1 : column);
        // A quote inside the list item. Its lines count from its own mark.
        if (at < line.length && line[at] == '>') {
          final inner = _indent.matchAsPrefix(line, at)![0]!;
          around ??= (lineDepth, items);
          depth = lineDepth += '>'.allMatches(inner).length;
          column = _columns(inner, inner.lastIndexOf('>') + 1, -1);
          at += inner.length;
          items = [];
        }
      }
      var inside = items.isEmpty ? 0 : items.last;
      // After a quote or unindented text [items] can miss the item we are in.
      // A code block must still end with it, or a memo would take in what
      // follows.
      final memoInside = lineDepth == 0 ? memos?.inside ?? 0 : 0;
      if (memoInside > inside) inside = memoInside;
      // Four or more extra spaces make it plain text or an indented block.
      final open = column < inside + 4 ? _fence.matchAsPrefix(line, at) : null;
      if (open != null) {
        fence = open[0];
        fenceDepth = lineDepth;
        fenceInside = inside;
        continue;
      }
      final todo = TodoLine.tryParse(line);
      final event = todo == null ? EventLine.tryParse(line) : null;
      if (todo != null) todos.add((i, todo));
      if (event != null) events.add((i, event));
      if (todo == null && event == null) continue;
      count.update(line, (n) => n + 1, ifAbsent: () => 1);
    }
    return (
      [
        for (final (i, todo) in todos)
          Todo(path, i, todo, hash, count[todo.raw]! > 1),
      ],
      [
        for (final (i, event) in events)
          Event(path, i, event, hash, count[event.raw]! > 1),
      ],
      memos == null ? const [] : _memos(memos.close()),
    );
  }

  List<Memo> _memos(List<(int, int, int)> blocks) {
    final found = [
      for (final (start, end, inside) in blocks)
        (
          start,
          MemoLines([for (var i = start; i <= end; i++) _line(i)], inside),
        ),
    ];
    final count = <String, int>{};
    for (final (_, memo) in found) {
      count.update(memo.raw.join('\n'), (n) => n + 1, ifAbsent: () => 1);
    }
    return [
      for (final (i, memo) in found)
        if (memo.text.trim().isNotEmpty)
          Memo(path, i, memo, hash, count[memo.raw.join('\n')]! > 1),
    ];
  }

  /// The column reached after the spaces and tabs from [from], if they start at
  /// [column].
  static int _columns(String space, int from, int column) {
    for (var i = from; i < space.length; i++) {
      column += space[i] == '\t' ? 4 - column % 4 : 1;
    }
    return column < 0 ? 0 : column;
  }

  /// First line after the properties block, or 0 if there is none.
  int _afterProperties() {
    if (_line(0).trimRight() != '---') return 0;
    for (var i = 1; i < _starts.length; i++) {
      if (_line(i).trimRight() == '---') return i + 1;
    }
    return 0;
  }

  static bool _hasBom(Uint8List b) =>
      b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF;
}

/// Finds the outermost list items that aren't todos or events, each with the
/// lines that belong to it. Lists in quotes don't count.
class _MemoFinder {
  final _found = <(int, int, int)>[];

  /// The open list item: its first and last line, and where its text starts.
  int? _start;
  int _end = 0, _inside = 0;

  /// Where the text of the open list item starts, or 0 outside one.
  int get inside => _start == null ? 0 : _inside;
  bool _isMemo = false;

  /// Whether plain text straight below would still belong to it.
  bool _runsOn = false;

  static final _checkbox = RegExp(r'\[.\](?=\s|$)', unicode: true);
  static final _rule = RegExp(r'[ \t]*([-*_])(?:[ \t]*\1){2,}[ \t]*$');

  /// A line in a code block. It belongs wherever the block started.
  void code(int i) {
    if (_start == null) return;
    _end = i;
    _runsOn = false;
  }

  /// Any other line.
  void see(int i, String line) {
    if (line.trim().isEmpty) return;
    final space = Note._spaces.matchAsPrefix(line)!;
    final column = Note._columns(space[0]!, 0, 0);
    final mark = Note._listMark.matchAsPrefix(line, space.end);
    final rule = _rule.matchAsPrefix(line) != null;
    if (_start != null) {
      final plain =
          mark == null &&
          !rule &&
          line[space.end] != '>' &&
          Note._standsAlone.matchAsPrefix(line, space.end) == null;
      if (column >= _inside || _runsOn && i == _end + 1 && plain) {
        _end = i;
        _runsOn = _isText(line, space.end);
        return;
      }
      close();
    }
    if (mark == null || rule) return;
    final gap = Note._spaces.matchAsPrefix(line, mark.end)!;
    final afterMark = column + mark.end - mark.start;
    final text = Note._columns(gap[0]!, 0, afterMark);
    _start = _end = i;
    _inside = text - afterMark > 4 || gap.end == line.length
        ? afterMark + 1
        : text;
    _isMemo =
        _checkbox.matchAsPrefix(line, gap.end) == null &&
        EventLine.tryParse(line) == null;
    _runsOn = _isText(line, space.end);
  }

  static bool _isText(String line, int at) {
    for (
      var mark = Note._listMark.matchAsPrefix(line, at);
      mark != null;
      mark = Note._listMark.matchAsPrefix(line, at)
    ) {
      at = Note._spaces.matchAsPrefix(line, mark.end)!.end;
    }
    return at < line.length &&
        Note._standsAlone.matchAsPrefix(line, at) == null &&
        _rule.matchAsPrefix(line, at) == null;
  }

  List<(int, int, int)> close() {
    final start = _start;
    if (start != null && _isMemo) _found.add((start, _end, _inside));
    _start = null;
    return _found;
  }
}

/// 64-bit FNV-1a. Only tells whether a note changed; not for security.
int fingerprint(Uint8List bytes) {
  var h = 0xcbf29ce484222325;
  for (final b in bytes) {
    h = (h ^ b) * 0x100000001b3;
  }
  return h;
}
