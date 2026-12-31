import 'todo_line.dart';

/// The lines of one memo: a list item and everything that belongs to it.
class MemoLines {
  MemoLines(this.raw, this._inside);

  /// Without their line endings.
  final List<String> raw;

  /// The column where the item's text starts. Lines indented this far are in
  /// the item.
  final int _inside;

  /// How much of each line is its list mark or indentation.
  late final List<int> _cuts = [
    for (final (i, line) in raw.indexed)
      line.trim().isEmpty ? line.length : _cut(line, first: i == 0).$1,
  ];
  late final List<String> _texts = [
    for (final (i, line) in raw.indexed) line.substring(_cuts[i]),
  ];

  /// What was written: the lines without list mark and indentation.
  late final String text = _texts.join('\n');

  static final _mark = RegExp(r'[ \t]*(?:[-*+]|\d{1,9}[.)])');

  /// Where the text of [line] starts, and whether it is indented far enough.
  (int, bool) _cut(String line, {bool first = false}) {
    final from = first ? _mark.matchAsPrefix(line)!.end : 0;
    var column = 0, at = 0;
    while (at < line.length && (at < from || column < _inside)) {
      if (at >= from && line[at] != ' ' && line[at] != '\t') break;
      column += line[at] == '\t' ? 4 - column % 4 : 1;
      at++;
    }
    return (at, column >= _inside);
  }

  /// Where a block ID such as ^abc123 at the end of [text] starts, with the
  /// space before it, or else the end of [text].
  static int beforeId(String text) {
    final at = tailStart(text, 0);
    return at < text.trimRight().length ? at : text.length;
  }

  /// [typed] without blank lines around it. Null if nothing is left.
  static String? tidy(String typed) {
    final lines = [
      for (final line in typed.replaceAll(RegExp(r'\r\n?'), '\n').split('\n'))
        line.trim().isEmpty ? '' : line,
    ];
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    final start = lines.indexWhere((line) => line.isNotEmpty);
    if (start < 0) return null;
    return lines.skip(start).join('\n');
  }

  /// The lines of a new memo, or null if there is no text.
  static List<String>? make(String typed) {
    final lines = tidy(typed)?.trim().split('\n');
    if (lines == null) return null;
    return [
      '- ${lines.first}',
      for (final line in lines.skip(1)) line.isEmpty ? '' : '  $line',
    ];
  }

  /// What to replace to make this memo say [typed]: [count] lines from [from]
  /// on. Lines that stay the same aren't touched. Null if there is no text.
  ({int from, int count, List<String> lines})? changed(String typed) {
    if (typed == text) return (from: 0, count: 0, lines: const []);
    final now = tidy(typed)?.split('\n');
    if (now == null) return null;
    // A list mark on a line of its own stays there.
    if (_texts.first.isEmpty && typed.trimLeft() != typed) {
      if (typed.startsWith(RegExp(r'[ \t]*[\r\n]'))) now.insert(0, '');
    }
    if (now.first != _texts.first) now[0] = now.first.trimLeft();

    final least = now.length < raw.length ? now.length : raw.length;
    var same = 0;
    while (same < least && now[same] == _texts[same]) {
      same++;
    }
    // The first line has the list mark, so it only ever pairs with the first.
    final most = least - (same == 0 ? 1 : same);
    var after = 0;
    while (after < most &&
        now[now.length - 1 - after] == _texts[raw.length - 1 - after]) {
      after++;
    }
    final end = raw.length - after;

    String? own(int i) => raw[i].trim().isNotEmpty && _cut(raw[i]).$2
        ? raw[i].substring(0, _cuts[i])
        : null;
    final indent =
        [for (var i = 1; i < raw.length; i++) ?own(i)].firstOrNull ??
        ' ' * _inside;
    String lead(int i) {
      if (i > 0) return i < end ? own(i) ?? indent : indent;
      final mark = raw[0].substring(0, _cuts[0]);
      return mark.trimRight() == mark ? '$mark ' : mark;
    }

    return (
      from: same,
      count: end - same,
      lines: [
        for (var i = same; i < now.length - after; i++)
          now[i].isEmpty ? '' : '${lead(i)}${now[i]}',
      ],
    );
  }
}
