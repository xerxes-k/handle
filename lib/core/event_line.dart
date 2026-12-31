import 'links.dart';
import 'reminder.dart';
import 'todo_line.dart';

/// When an event is. Dates are `YYYY-MM-DD` and times are minutes after
/// midnight, so no time zone is involved.
///
/// [until] is the last day, or null if that is [date]. No [start] means all
/// day. No [end] means only the start is known.
typedef When = ({String date, String? until, int? start, int? end});

/// One event line, without its line ending: a list item with `[event:: date]`
/// and no checkbox.
class EventLine {
  EventLine._(
    this.raw,
    this._from,
    this._date,
    this._until,
    this._time,
    this._remind,
    this.when,
  );

  final String raw;
  final When when;

  /// Where the text and fields start, and where they end before a block ID.
  final int _from;
  late final int _to = tailStart(raw, _from);
  final _Field _date;
  final _Field? _until, _time, _remind;

  late final Reminder? reminder = _remind == null
      ? null
      : Reminder.parse(_remind.value);

  /// A reminder that Handle can't read.
  String? get oddReminder => reminder == null ? _remind?.value : null;

  /// What Handle couldn't read as a time. The event then shows as all day.
  String? get oddTime =>
      when.start == null && _time != null ? _time.value : null;

  /// The line without its list mark, these fields and block ID, with its links
  /// as written.
  late final String text = [
    for (final (start, end) in _gaps) raw.substring(start, end).trim(),
  ].where((s) => s.isNotEmpty).join(' ');

  /// [text] for showing: links by name.
  late final String title = showLinks(text);

  /// The names it links to, in small letters.
  late final Set<String> names = linksIn(text);

  static final _marks = RegExp(r'[\s>]*(?:(?:[-*+]|\d{1,9}[.)])[ \t]+[\s>]*)+');
  static final _checkbox = RegExp(r'\[.\](?=\s|$)', unicode: true);
  static final _code = RegExp(r'(?<!`)(`+)[^`]+\1');
  static RegExp _field(String name) =>
      RegExp('\\[\\s*$name\\s*::([^\\[\\]]*)\\]', caseSensitive: false);
  static final _eventField = _field('event');
  static final _endField = _field('end');
  static final _timeField = _field('time');
  static final _remindField = _field('remind');
  static final _times = RegExp(
    r'^(\d{1,2}):(\d{2})(?:\s*[-–~]\s*(\d{1,2}):(\d{2}))?$',
  );

  /// Null for anything but an event with a real date.
  static EventLine? tryParse(String line) {
    if (!line.contains('::')) return null; // Quick, for most lines.
    final marks = _marks.matchAsPrefix(line);
    if (marks == null || _checkbox.matchAsPrefix(line, marks.end) != null) {
      return null;
    }
    // Code is blanked out, not removed, so positions stay right.
    final plain = line.contains('`')
        ? line.replaceAllMapped(_code, (m) => '`' * m[0]!.length)
        : line;
    _Field? find(RegExp field) {
      final m = field.firstMatch(plain);
      if (m == null) return null;
      final value = m[1]!, start = m.end - 1 - value.length;
      final left = value.length - value.trimLeft().length;
      return (
        start: m.start,
        end: m.end,
        at: start + left,
        value: value.trim(),
      );
    }

    final event = find(_eventField);
    if (event == null || !isRealDate(event.value)) return null;
    final until = find(_endField), time = find(_timeField);
    return EventLine._(
      line,
      marks.end,
      event,
      until,
      time,
      find(_remindField),
      _when(event.value, until?.value, time?.value),
    );
  }

  static When _when(String date, String? until, String? time) {
    var last = until != null && isRealDate(until) && until.compareTo(date) > 0
        ? until
        : null;
    int? minutes(String? h, String? m, int most) {
      if (h == null) return null;
      final hour = int.parse(h), minute = int.parse(m!);
      final all = hour * 60 + minute;
      return minute < 60 && all <= most ? all : null;
    }

    final m = _times.firstMatch(time ?? '');
    final start = minutes(m?[1], m?[2], 1439),
        end = minutes(m?[3], m?[4], 1440);
    if (start == null || (m![3] != null && end == null)) {
      return (date: date, until: last, start: null, end: null);
    }
    if (end != null && end < start) last ??= dayAfter(date);
    return (date: date, until: last, start: start, end: end);
  }

  /// A new line, or null if it would not read back as this event.
  static String? make(String text, When when) =>
      _checked('- $text [event:: ${when.date}]${_added(when)}', text, when);

  static String _added(When when) =>
      '${when.until == null ? '' : ' [end:: ${when.until}]'}'
      '${when.start == null ? '' : ' [time:: ${_clock(when)}]'}';

  static String _clock(When w) =>
      '${clock(w.start!)}${w.end == null ? '' : '-${clock(w.end!)}'}';

  /// The line with this text and time, leaving everything else as it is. Null
  /// if it would not read back as asked, so nothing should be written.
  String? changed({required String text, required When when}) {
    // Later positions first, so the earlier ones stay right.
    final edits = <(int, int, String)>[];
    void set(_Field field, String? value) => edits.add(
      value == null
          ? (_spaceBefore(field.start), field.end, '')
          : (field.at, field.at + field.value.length, value),
    );
    if (when != this.when) {
      var added = '';
      if (when.date != this.when.date) set(_date, when.date);
      if (_until == null) {
        if (when.until != null) added += ' [end:: ${when.until}]';
      } else if (_until.value != when.until) {
        set(_until, when.until);
      }
      if (when.start != this.when.start || when.end != this.when.end) {
        final time = when.start == null ? null : _clock(when);
        if (_time != null) {
          set(_time, time);
        } else if (time != null) {
          added += ' [time:: $time]';
        }
      }
      if (added.isNotEmpty) edits.add((_date.end, _date.end, added));
    }
    if (text != this.text) {
      final used = [
        for (final (start, end) in _gaps)
          if (raw.substring(start, end).trim().isNotEmpty) (start, end),
      ];
      if (used.isEmpty) edits.add((_from, _from, '$text '));
      for (final (i, (start, end)) in used.indexed) {
        final part = raw.substring(start, end);
        final from = start + part.length - part.trimLeft().length;
        final to = start + part.trimRight().length;
        edits.add(i == 0 ? (from, to, text) : (_spaceBefore(from), to, ''));
      }
    }
    edits.sort((a, b) => a.$1 != b.$1 ? b.$1 - a.$1 : b.$2 - a.$2);
    var line = raw;
    for (final (start, end, value) in edits) {
      line = line.replaceRange(start, end, value);
    }
    return _checked(line, text, when);
  }

  /// The line with this reminder, or with none. Null if it would not read back
  /// as asked, so nothing should be written.
  String? withReminder(Reminder? reminder) {
    final old = _remind, mark = '[remind:: ${reminder?.mark}]';
    var line = raw;
    if (reminder == null) {
      // All of them, or the next one would count.
      for (final m in reminderMarks(raw).reversed) {
        line = line.replaceRange(_spaceBefore(m.start), m.end, '');
      }
    } else if (old != null) {
      line = raw.replaceRange(old.start, old.end, mark);
    } else {
      final after = [
        _date.end,
        ?_until?.end,
        ?_time?.end,
      ].reduce((a, b) => a > b ? a : b);
      line = raw.replaceRange(after, after, ' $mark');
    }
    final result = tryParse(line);
    return (reminder == null || result?.text == text) &&
            result?.when == when &&
            result?.reminder == reminder &&
            result?.oddReminder == null
        ? line
        : null;
  }

  static String? _checked(String line, String text, When when) {
    if (text.isEmpty || line.contains(RegExp(r'[\r\n]'))) return null;
    final result = tryParse(line);
    return result?.text == text && result?.when == when ? line : null;
  }

  int _spaceBefore(int at) => at > _from && raw[at - 1] == ' ' ? at - 1 : at;

  /// The parts between the fields.
  late final List<(int, int)> _gaps = () {
    final fields = [_date, ?_until, ?_time, ?_remind]
      ..sort((a, b) => a.start - b.start);
    final gaps = <(int, int)>[];
    var at = _from;
    for (final f in fields) {
      gaps.add((at, f.start));
      at = f.end;
    }
    if (at < _to) gaps.add((at, _to));
    return gaps;
  }();
}

/// A field from its bracket to its bracket, and where its value is.
typedef _Field = ({int start, int end, int at, String value});

/// `14:05` for 845.
String clock(int minutes) =>
    '${'${minutes ~/ 60}'.padLeft(2, '0')}:${'${minutes % 60}'.padLeft(2, '0')}';

/// The date after [date], both `YYYY-MM-DD`.
String dayAfter(String date) => daysAfter(date, 1);

String daysAfter(String date, int days) =>
    isoDate(DateTime.parse('${date}T00:00:00Z').add(Duration(days: days)));
