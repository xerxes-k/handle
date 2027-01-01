import 'links.dart';
import 'reminder.dart';

/// One checkbox line, without its line ending.
class TodoLine {
  TodoLine._(this.raw, this._mark, this.done, this._reminders, _Fields fields)
    : text = _reminders.isEmpty ? fields.text : _withoutReminders(fields.text),
      due = fields.due,
      _dueFields = fields.dueFields,
      _textEnd = fields.textEnd,
      _doneField = fields.doneField;

  final String raw;

  /// Position of the character between the brackets.
  final int _mark;
  final bool done;

  /// What to show: the line without its checkbox, dates and other fields.
  final String text;

  /// `YYYY-MM-DD`, or null if there is none that the Tasks plugin would read.
  final String? due;

  /// Every due date Tasks reads, last in the line first. The one nearest the
  /// start wins, as in the plugin. It may be an impossible date.
  final List<_Span> _dueFields;

  /// Where reminders are written. Only the first counts.
  final List<RegExpMatch> _reminders;

  late final Reminder? reminder = _reminders.isEmpty
      ? null
      : Reminder.parse(_reminders.first[1]!);

  /// A reminder that Handle can't read.
  String? get oddReminder => _reminders.isEmpty || reminder != null
      ? null
      : _reminders.first[1]!.trim();

  /// Where the text ends and the fields Tasks reads begin.
  final int _textEnd;

  /// The last done date Tasks reads.
  final _Span? _doneField;

  /// Handle can't create the next occurrence, so it won't tick these.
  bool get repeats => raw.contains('🔁');

  static final _checkbox = RegExp(
    r'^[\s>]*(?:[-*+]|\d+[.)])[ \t]+\[([ xX])\](?=\s|$)',
  );

  /// Null for anything but an open or done checkbox.
  static TodoLine? tryParse(String line) {
    final m = _checkbox.firstMatch(line);
    if (m == null) return null;
    return TodoLine._(
      line,
      m.end - 2,
      m[1] != ' ',
      reminderMarks(line),
      _readFields(line, m.end),
    );
  }

  static final _lastDone = RegExp(r' ✅ \d{4}-\d{2}-\d{2}$');

  /// The line ticked, with a done date. [untick] gives back exactly [raw].
  String tick(String today) {
    final (body, tail) = _split();
    return '${_marked(body, 'x')} ✅ $today$tail';
  }

  String untick() {
    final (body, tail) = _split();
    final open = _marked(body, ' ');
    if (_lastDone.hasMatch(open)) {
      return open.replaceFirst(_lastDone, '') + tail;
    }
    // Ticked elsewhere, with something after the done date.
    final done = _doneField;
    return _marked(done == null ? raw : _without(raw, done), ' ');
  }

  /// The line as it is, or would be, when not ticked.
  String get asOpen => done ? untick() : raw;

  /// The line with this due date, or with none. Null if Tasks could not read
  /// the date there, so nothing should be written.
  String? withDue(String? date) {
    final String changed;
    if (date == null) {
      // Last first, so the earlier positions stay right.
      changed = _dueFields.fold(raw, _without);
    } else if (_dueFields.isNotEmpty) {
      final end = _dueFields.last.end;
      changed = raw.replaceRange(end - date.length, end, date);
    } else {
      final (body, tail) = _split();
      changed = '$body 📅 $date$tail';
    }
    final result = tryParse(changed);
    return result != null && result.due == date ? changed : null;
  }

  /// The line with a link to [name], before the fields: Tasks reads those only
  /// at the end.
  String withLink(String name) => _withText('[[$name]]');

  /// [text] for showing: links by name, without those to [hidden] at its end.
  /// Inside a sentence they stay, and so they do if nothing else is left.
  String title(Set<String> hidden) =>
      showLinks(_linksAtEnd(text, 0, text.length, hidden).fold(text, _without))
          .trim();

  /// The links to [names] that only links, tags and reminders follow, last
  /// first. None if nothing but tags and reminders would be left.
  static List<_Span> _linksAtEnd(
    String line,
    int from,
    int end,
    Set<String> names, [
    List<RegExpMatch> reminders = const [],
  ]) {
    if (names.isEmpty) return const [];
    final found = <_Span>[];
    final links = {for (final link in linkSpans(line)) link.end: link};
    final marks = {for (final m in reminders) m.end: m.start};
    var others = false;
    bool space(int i) => line[i].trim().isEmpty;
    while (true) {
      while (end > from && space(end - 1)) {
        end--;
      }
      if (end <= from) return others ? found : const [];
      if (marks[end] case final start?) {
        end = start;
        continue;
      }
      final link = links[end];
      var start = link?.start ?? end;
      if (link == null) {
        while (start > from && !space(start - 1)) {
          start--;
        }
        if (line[start] != '#') return found;
      } else if (start > from && !space(start - 1)) {
        // Part of a word, or a picture.
        return found;
      } else if (names.contains(link.name)) {
        found.add((start: start, end: end));
      } else {
        others = true;
      }
      end = start;
    }
  }

  /// The line with its links to the event [from] replaced by one to [to]. Either
  /// may be null, for none. Only links that [title] leaves out with these [hidden]
  /// names are deleted: others leave their words. Null if
  /// anything else would read differently, so nothing should be written.
  String? withEvent({String? from, String? to, Set<String> hidden = const {}}) {
    final old = from?.toLowerCase(), wanted = to?.toLowerCase();
    if (old == wanted) return raw;
    var changed = raw;
    if (old != null) {
      final atEnd = _linksAtEnd(raw, _mark + 2, _textEnd, hidden, _reminders);
      for (final link in linkSpans(raw).reversed) {
        if (link.name != old) continue;
        final span = (start: link.start, end: link.end);
        changed = atEnd.contains(span)
            ? _without(changed, span)
            : changed.replaceRange(link.start, link.end, link.shown);
      }
    }
    if (to != null && !linksIn(changed).contains(wanted)) {
      final line = tryParse(changed);
      if (line == null) return null;
      changed = line.withLink(to);
    }
    final result = tryParse(changed);
    final names = linksIn(raw)..remove(old);
    if (wanted != null) names.add(wanted);
    return result != null &&
            result.done == done &&
            result.repeats == repeats &&
            result.reminder == reminder &&
            result.oddReminder == oddReminder &&
            // A link after the date kept Tasks from reading it.
            (due == null || result.due == due) &&
            linksIn(changed).length == names.length &&
            linksIn(changed).containsAll(names)
        ? changed
        : null;
  }

  String _withText(String added) {
    final spaced = raw.substring(0, _textEnd).trimRight().length == _textEnd;
    return raw.replaceRange(_textEnd, _textEnd, spaced ? ' $added' : '$added ');
  }

  /// The line with this reminder, or with none. Null if it would not read back
  /// as asked, so nothing should be written.
  String? withReminder(Reminder? reminder) {
    final String changed;
    if (reminder == null) {
      changed = _reminders.reversed.fold(
        raw,
        (line, m) => _without(line, (start: m.start, end: m.end)),
      );
    } else if (_reminders.isNotEmpty) {
      final m = _reminders.first;
      changed = raw.replaceRange(m.start, m.end, '[remind:: ${reminder.mark}]');
    } else {
      changed = _withText('[remind:: ${reminder.mark}]');
    }
    final result = tryParse(changed);
    String words(String s) => s.replaceAll(RegExp(r'\s+'), '');
    return result != null &&
            result.done == done &&
            result.reminder == reminder &&
            result.oddReminder == null &&
            // Without a reminder at the end, Tasks may read more fields.
            (reminder == null ||
                words(result.text) == words(text) && result.due == due)
        ? changed
        : null;
  }

  static String _withoutReminders(String text) =>
      reminderMarks(text).reversed
          .fold(text, (s, m) => _without(s, (start: m.start, end: m.end)))
          .trim();

  /// Removes a field and the space before it, unless what follows needs that
  /// space: `- [ ]⏫` is no longer a todo.
  static String _without(String line, _Span field) {
    final joins = field.end < line.length && line[field.end].trim().isNotEmpty;
    final spaced = field.start > 0 && line[field.start - 1] == ' ' && !joins;
    return line.replaceRange(field.start - (spaced ? 1 : 0), field.end, '');
  }

  (String, String) _split() {
    final at = tailStart(raw, _mark + 2);
    return (raw.substring(0, at), raw.substring(at));
  }

  String _marked(String body, String mark) =>
      body.replaceRange(_mark, _mark + 1, mark);

  // The Tasks plugin's own rules (DefaultTaskSerializer.ts): take known fields
  // off the end, in any order, until something isn't recognised.
  static const _date = r'\uFE0F? *(\d{4}-\d{2}-\d{2})$';
  static final _due = RegExp('(?:📅|📆|🗓)$_date');
  static final _done = RegExp('✅$_date');
  static final _blockId = RegExp(r' \^[a-zA-Z0-9-]+$');
  static final _tag = RegExp(r'(^|\s)#[^ !@#$%^&*(),.?":{}|<>]+$');
  static final _others = [
    RegExp('(?:🔺|⏫|🔼|🔽|⏬)\\uFE0F?\$'),
    RegExp('(?:❌|⏳|⌛|🛫|➕)$_date'),
    RegExp(r'🔁\uFE0F? *[a-zA-Z0-9, !]+$'),
    RegExp(r'🏁\uFE0F? *[a-zA-Z]+$'),
    RegExp(r'🆔\uFE0F? *[a-zA-Z0-9-_]+$'),
    RegExp(r'⛔\uFE0F? *[a-zA-Z0-9-_]+(?: *, *[a-zA-Z0-9-_]+)*$'),
  ];

  static _Fields _readFields(String line, int from) {
    final body = line.substring(from);
    // [rest] only ever loses its end, so this turns its positions into the
    // line's.
    final offset = from + body.length - body.trimLeft().length;
    var rest = body.trim().replaceFirst(_blockId, '').trim();
    _Span span(Match m) => (start: offset + m.start, end: offset + m.end);
    String? due;
    final dueFields = <_Span>[];
    _Span? doneField;
    var tags = '';
    var matched = true;
    // Same limit as the plugin.
    for (var run = 0; matched && run <= 20; run++) {
      matched = false;
      void take(RegExp field, [void Function(Match)? use]) {
        final m = field.firstMatch(rest);
        if (m == null) return;
        use?.call(m);
        rest = rest.substring(0, m.start).trim();
        matched = true;
      }

      take(_due, (m) {
        due = m[1];
        dueFields.add(span(m));
      });
      take(_done, (m) => doneField ??= span(m));
      for (final field in _others) {
        take(field);
      }
      take(_tag, (m) => tags = '${m[0]!.trim()} $tags');
    }
    final text = '$rest $tags'.trim();
    return (
      text: text,
      due: due != null && isRealDate(due!) ? due : null,
      dueFields: dueFields,
      textEnd: offset + rest.length,
      doneField: doneField,
    );
  }
}

typedef _Span = ({int start, int end});
typedef _Fields = ({
  String text,
  String? due,
  List<_Span> dueFields,
  int textEnd,
  _Span? doneField,
});

/// Whether [s] is `YYYY-MM-DD` and in the calendar.
bool isRealDate(String s) {
  final d = DateTime.tryParse('${s}T00:00:00Z');
  return d != null && isoDate(d) == s;
}

final _tail = RegExp(r'(?:\s+\^[a-zA-Z0-9-]+)?\s*$');

/// Where the spaces at the end of [line] start, with a block ID such as ^abc123
/// if there is one. Looks no further back than [from].
int tailStart(String line, int from) {
  // Going back from the end keeps this quick on very long lines.
  var end = line.length;
  while (end > from && line[end - 1].trim().isEmpty) {
    end--;
  }
  var start = end;
  while (start > from && line[start - 1].trim().isNotEmpty) {
    start--;
  }
  while (start > from && line[start - 1].trim().isEmpty) {
    start--;
  }
  return start + _tail.firstMatch(line.substring(start))!.start;
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
