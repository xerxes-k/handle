import 'event_line.dart';
import 'todo_line.dart';

/// When to remind of an item, as in `[remind:: 1 day before, 09:00]`. All but a
/// [FixedReminder] follow the item's own date.
sealed class Reminder {
  const Reminder();

  static final _fixed = RegExp(r'^(\d{4}-\d{2}-\d{2})\s+(\d{1,2}):(\d{2})$');
  static final _day = RegExp(
    r'^(?:on the day|(\d{1,3}) days? before)(?:(?:\s*,\s*|\s+)(\d{1,2}):(\d{2}))?$',
    caseSensitive: false,
  );
  static final _start = RegExp(
    r'^(?:at start|(\d{1,4}) (minute|hour)s? before)$',
    caseSensitive: false,
  );

  /// Null if [text] is none of the forms that [mark] gives.
  static Reminder? parse(String text) {
    int? time(String? hour, String? minute) {
      final h = int.parse(hour!), m = int.parse(minute!);
      return h < 24 && m < 60 ? h * 60 + m : null;
    }

    final value = text.trim();
    if (_fixed.firstMatch(value) case final m?) {
      final at = time(m[2], m[3]);
      return at != null && isRealDate(m[1]!) ? FixedReminder(m[1]!, at) : null;
    }
    if (_day.firstMatch(value) case final m?) {
      final days = int.parse(m[1] ?? '0');
      if (m[2] == null) {
        return days == 0
            ? const DayReminder(0, 9 * 60)
            : StartReminder(days * _dayLength);
      }
      final at = time(m[2], m[3]);
      return at == null ? null : DayReminder(days, at);
    }
    if (_start.firstMatch(value) case final m?) {
      final count = int.parse(m[1] ?? '0');
      final hours = m[2]?.toLowerCase() == 'hour';
      return StartReminder(hours ? count * 60 : count);
    }
    return null;
  }

  /// How it is written in the note.
  String get mark;

  /// The local time to remind at, as `2026-12-29 09:00`, for an item that is at
  /// [when]. Null if that has no date, or no start time to count from.
  String? at(When? when);

  @override
  bool operator ==(Object other) => other is Reminder && other.mark == mark;
  @override
  int get hashCode => mark.hashCode;
}

const _dayLength = 24 * 60;

/// At a date and time of its own.
class FixedReminder extends Reminder {
  const FixedReminder(this.date, this.time);
  final String date;

  /// Minutes after midnight.
  final int time;
  @override
  String get mark => '$date ${clock(time)}';
  @override
  String at(When? when) => mark;
}

/// At a time on the item's day, or some days before.
class DayReminder extends Reminder {
  const DayReminder(this.days, this.time);
  final int days, time;
  @override
  String get mark =>
      '${days == 0 ? 'on the day' : '${_count(days, 'day')} before'}, '
      '${clock(time)}';
  @override
  String? at(When? when) =>
      when == null ? null : '${daysAfter(when.date, -days)} ${clock(time)}';
}

/// Some minutes before the start.
class StartReminder extends Reminder {
  const StartReminder(this.minutes);
  final int minutes;
  @override
  String get mark => switch (minutes) {
    0 => 'at start',
    _ when minutes % _dayLength == 0 =>
      '${_count(minutes ~/ _dayLength, 'day')} before',
    _ when minutes % 60 == 0 => '${_count(minutes ~/ 60, 'hour')} before',
    _ => '${_count(minutes, 'minute')} before',
  };

  @override
  String? at(When? when) {
    if (when == null) return null;
    var start = when.start;
    if (start == null) {
      // Without a start time only whole days make sense, in the morning.
      if (minutes == 0 || minutes % _dayLength != 0) return null;
      start = 9 * 60;
    }
    final time = start - minutes;
    return '${daysAfter(when.date, (time / _dayLength).floor())} '
        '${clock(time % _dayLength)}';
  }
}

String _count(int n, String unit) => '$n $unit${n == 1 ? '' : 's'}';

final _mark = RegExp(r'\[\s*remind\s*::([^\[\]]*)\]', caseSensitive: false);
final _code = RegExp(r'(?<!`)(`+)[^`]+\1');

/// The reminders written in [line], outside code.
List<RegExpMatch> reminderMarks(String line) {
  if (!line.contains('::')) return const []; // Quick, for most lines.
  // Code is blanked out, not removed, so positions stay right.
  final plain = line.contains('`')
      ? line.replaceAllMapped(_code, (m) => '`' * m[0]!.length)
      : line;
  return _mark.allMatches(plain).toList();
}
