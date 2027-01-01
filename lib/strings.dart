import 'calendar_view.dart';
import 'core/event_line.dart';
import 'core/links.dart';
import 'core/note.dart';
import 'core/reminder.dart';
import 'core/sections.dart';
import 'core/todo_line.dart';
import 'core/vault.dart';

/// All wording shown in the app, in one place for later translation.
abstract final class S {
  static const app = 'Handle';
  static const refresh = 'Refresh';
  static const changeFolder = 'Change vault folder';
  static const pickFolder = 'Choose vault folder';
  static const ok = 'OK';
  static const cancel = 'Cancel';
  static const close = 'Close';
  static const add = 'Add';
  static const newTodo = 'New todo';
  static const save = 'Save';
  static const todo = 'Todo';
  static const todos = 'Todos';
  static const calendar = 'Calendar';
  static const memos = 'Memos';
  static const newMemo = 'New memo';
  static const editMemo = 'Edit memo';
  static const deleteMemo = 'Delete memo';
  static const deleteMemoTitle = 'Delete this memo?';
  static const memoDeleted = 'Memo deleted.';
  static const memoChanged =
      'Not saved: this memo changed or is gone since you opened it. Copy your '
      'text, go back and open the memo again.';
  static const more = 'More';
  static const noMemos = 'No memos yet.';
  static const noEventMemos = 'No memos for this event yet.';
  static const link = 'Link';
  static const chooseLink = 'Link to a note or event';
  static const searchLinks = 'Search all notes and events';
  static const nothingFound = 'Nothing found.';
  static const newEvent = 'New event';
  static const editEvent = 'Edit event';
  static const deleteEvent = 'Delete event';
  static const delete = 'Delete';
  static const deleteTitle = 'Delete this event?';
  static const deleted = 'Event deleted.';
  static const eventGone =
      'This event was changed or removed outside Handle. Go back and open it '
      'again.';
  static const noEventTodos = 'No todos for this event yet.';
  static const goToToday = 'Go to today';
  static const allDay = 'All day';
  static const starts = 'Starts';
  static const ends = 'Ends';
  static const noEndTime = 'No end time';
  static const endsBeforeStart = 'It ends before it starts.';
  static const chooseEvent = 'Choose an event';
  static const noEvent = 'No event';
  static const search = 'Search all events';
  static const nameEvent = 'Name this event';
  static const name = 'Name';
  static const whyName =
      'Its todos and memos find it by name, so its title becomes a link. No note is '
      'made.';
  static const whyNameToo =
      'Its todos and memos find it by name, so a link is added after its title. No note '
      'is made.';
  static const cannotName =
      "This event's title has links that other events share, so Handle can't "
      'name it. Give it a [[name]] of its own in Obsidian.';

  static String nameTaken(String free) =>
      'Another event has this name. Try "$free".';
  static String useName(String free) => 'Use "$free"';
  static String oddTime(String time) =>
      "The time in the note can't be read: \"$time\"";
  static String noTarget(String name) => 'No note or event is called "$name".';

  static String mode(CalendarMode mode) => switch (mode) {
    CalendarMode.month => 'Month',
    CalendarMode.week => 'Week',
    CalendarMode.day => 'Day',
  };
  static String weekday(int day) =>
      const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][day - 1];
  static String day(String date) =>
      '${weekday(DateTime.parse(date).weekday)} $date';
  static String time(When w) =>
      '${clock(w.start!)}${w.end == null ? '' : '–${clock(w.end!)}'}';
  static String when(When w) {
    final last = w.until;
    if (w.start == null) {
      return '${day(w.date)}${last == null ? '' : ' – ${day(last)}'} · $allDay';
    }
    if (last == null) return '${day(w.date)} · ${time(w)}';
    final end = w.end == null ? '' : ' ${clock(w.end!)}';
    return '${day(w.date)} ${clock(w.start!)} – ${day(last)}$end';
  }

  static const reminders = 'Reminders';
  static const remindMe = 'Remind me';
  static const otherTime = 'Choose date and time';
  static const noReminder = 'No reminder';
  static const timeOver = 'This time has passed';
  static const reminderLost =
      "A reminder is due, but Handle couldn't read the note";
  static const reminderGone =
      'This item was changed or removed. Look for it in the lists.';
  static const remindersNotAllowed =
      "Android doesn't let Handle show notifications, so your reminders won't "
      'come.';
  static const nothingAllowed =
      "Android doesn't let Handle show notifications, so neither your "
      'reminders nor the morning report will come.';

  static String pickLater(String at) =>
      '${S.at(at)} is not in the future, so no reminder was set.';

  /// [at] is like `2026-12-29 09:00`.
  static String at(String at) =>
      '${day(at.substring(0, 10))} · ${at.substring(11)}';
  static String reminder(Reminder r) => switch (r) {
    FixedReminder() => at(r.mark),
    DayReminder(:final days, :final time) =>
      '${switch (days) {
        0 => 'On the day',
        1 => 'The day before',
        _ => '$days days before',
      }} at ${clock(time)}',
    StartReminder(minutes: 0) => 'When it starts',
    StartReminder() => r.mark,
  };
  static String nowReminder(Reminder r) => 'Now: ${reminder(r)}';

  /// What to say about an item's reminder. Null if it has none.
  static String? reminderOf(Item item) {
    final r = item.reminder, odd = item.oddReminder;
    if (odd != null) return 'The reminder in the note can\'t be read: "$odd"';
    if (r == null) return null;
    if (item.remindAt != null) return 'Reminder: ${reminder(r)}';
    return item.when == null
        ? 'No reminder will come: "${r.mark}" needs a due date.'
        : 'No reminder will come: "${r.mark}" needs a start time.';
  }

  static const report = 'Morning report';
  static const reportReady = 'Your morning report is ready';
  static const reportSettings = 'Report settings';
  static const today = 'Today';
  static const nothing = '–';
  static const nothingToday = 'Nothing due today.';
  static const nothingOnDay = 'Nothing on this day.';
  static const dailyReport = 'Tell me each morning';
  static const aboutReport =
      'A notification says that the report is ready, every day. If none comes, '
      'something is wrong.';
  static const reportTime = 'Time';
  static const reportFailed = "Android didn't answer. Go back and try again.";
  static const notAllowed =
      "Android doesn't let Handle show notifications, so the morning report "
      "can't tell you that it is ready.";
  static const allowNotifications = 'Allow';
  static const restricted =
      "Android keeps Handle from working in the background, so the report "
      "and reminders may not come. Allow it in Android's settings: Apps, Handle, Battery.";
  static const mayMiss =
      'If Handle is stopped in Android\'s settings, no report or reminder '
      'comes until you open it again.';
  static const mayMissSamsung =
      '$mayMiss Samsung phones also put apps to sleep. To prevent that, add '
      'Handle to "Never sleeping apps" in Settings, Battery, Background usage '
      'limits.';

  /// `<3>` stands for three open todos.
  static String withCount(String text, int open) =>
      open == 0 ? text : '$text <$open>';
  static String moreTodos(int more) => '+ $more';
  static String todoTitle(Todo todo, EventIndex events) {
    final title = todo.parsed.title(events.hidden(todo));
    return title.isEmpty ? noText : title;
  }

  static String titleOf(EventLine e) => e.title.isEmpty ? noText : e.title;

  /// An event on [date], the first day it is listed on.
  static String reportEvent(EventLine e, int open, String date) {
    final w = e.when, last = w.until;
    final start = w.date == date && w.start != null
        ? '${clock(w.start!)} '
        : '';
    // One that only runs past midnight isn't a longer event.
    final overnight =
        last == dayAfter(w.date) && w.end != null && w.end! <= (w.start ?? 0);
    final until = last == null || last == date || overnight
        ? ''
        : ', until ${_near(last, date)}';
    return withCount('$start${titleOf(e)}$until', open);
  }

  /// A day after [from]: the weekday alone, if it is within a week.
  static String _near(String date, String from) =>
      date.compareTo(daysAfter(from, 7)) < 0
      ? weekday(DateTime.parse(date).weekday)
      : _short(DateTime.parse(date));
  static String _short(DateTime d) =>
      '${d.day} '
      '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]}';
  static String reportDay(String date) {
    final d = DateTime.parse(date);
    return '${weekday(d.weekday)} ${_short(d)}';
  }

  static String lastChange(DateTime t) =>
      'Newest change to a note on this phone: ${reportDay(isoDate(t))}, '
      '${clock(t.hour * 60 + t.minute)}. Open Obsidian to sync newer ones.';

  static const openFailed = "Couldn't open the note in Obsidian.";
  static const noObsidian = "Obsidian isn't installed on this phone.";
  static const backups = 'Backups';
  static const noBackups = 'No backups yet.';
  static const aboutBackups =
      'Notes as they were just before each of the last 30 changes. Tap one to '
      'read it or save a copy.';
  static const unknownNote = 'Unknown note';
  static const backupFailed = "Couldn't read the backup.";
  static const saveCopy = 'Save a copy';
  static const copySaved = 'Copy saved.';
  static const copyFailed =
      "Couldn't save the copy. Handle won't replace an existing file.";
  static const welcome =
      'Choose your Obsidian vault folder. Handle only reads and changes notes '
      'in that folder.';
  static const slow =
      'Turn on "All files access" to read notes much faster and see changes at '
      'once. Handle still only reads notes in this folder.';
  static const allow = 'Open settings';
  static const settingsFailed =
      "Couldn't open it. Look in Android's settings, under special app access.";
  static const lost =
      "Handle can't open the vault folder. It may have been moved or renamed, "
      'or permission was removed. Choose it again.';
  static const notOnDevice =
      "Choose a folder in the phone's own storage, not a cloud folder.";
  static const pickFailed = "Android couldn't open that folder. Try again.";
  static const scanFailed = "Couldn't read the vault. Try refreshing.";
  static const oldList =
      "Couldn't read the vault again, so this may be out of date. Try "
      'refreshing.';
  static const noTodos = 'No open todos found.';
  static const noText = '(no text)';
  static const noDate = 'No date';
  static const repeating = 'Repeating todo. Change it in Obsidian.';
  static const reading = 'Reading notes…';
  static const repairTitle = 'A change was interrupted';
  static const attentionTitle = 'Check this note';

  static String due(String date) => 'Due $date';
  static const date = 'Date';
  static const changeDate = 'Change date';
  static const openNote = 'Open note';
  static const openEvent = 'Open event';
  static const event = 'Event';
  static const linkEvent = 'Link to event';
  static const changeEvent = 'Change event';
  static const reminderLabel = 'Reminder';

  /// In a list, where there is little room.
  static const repeats = 'Repeats';
  static const reminderProblem = "Reminder won't come";
  static String overdue(String day) => 'Overdue, $day';

  /// `Today` or `28 Dec`, with the year if it could be mistaken.
  static String shortDay(String date, String today) {
    if (date == today) return S.today;
    final d = DateTime.parse('${date}T00:00:00Z');
    final far = d.difference(DateTime.parse('${today}T00:00:00Z')).inDays.abs();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${d.day} ${months[d.month - 1]}${far > 180 ? ' ${d.year}' : ''}';
  }

  static String currentDate(String date) => 'Now due $date';
  static String currentDay(String date) => 'Now ${day(date)}';
  static String section(Section s, int open) => switch (s) {
    Section.overdue => 'Overdue · $open',
    Section.today => 'Today · $open',
    Section.upcoming => 'Upcoming · $open',
    Section.inbox => 'Inbox · $open',
  };
  static const fold = 'Hide';
  static const unfold = 'Show';
  static String addedTo(String path) => 'Added to $path.';

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String beforeChange(DateTime t) =>
      'Before the change on ${t.year}-${_two(t.month)}-${_two(t.day)} at '
      '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';

  /// A text file, so that a copy saved in the vault doesn't add its todos again.
  static String backupName(String? path, DateTime t) {
    final note = (path ?? 'note').split('/').last;
    final name = note.toLowerCase().endsWith('.md')
        ? note.substring(0, note.length - 3)
        : note;
    return '$name backup ${t.year}-${_two(t.month)}-${_two(t.day)} '
        '${_two(t.hour)}${_two(t.minute)}${_two(t.second)}.txt';
  }

  static String stats(int notes, int open, Duration first, Duration? again) =>
      '$notes notes · $open open todos\n'
      'First scan ${first.inMilliseconds} ms · '
      'Refresh ${again == null ? '–' : '${again.inMilliseconds} ms'}';

  static String unreadable(List<String> paths) =>
      "Couldn't read ${paths.length} "
      '${paths.length == 1 ? 'note' : 'notes'}. The file may be damaged or '
      'not valid UTF-8:\n${paths.take(5).join('\n')}'
      '${paths.length > 5 ? '\n…' : ''}';

  /// Null if there is nothing to say.
  static String? edit(EditResult result, String path) => switch (result) {
    EditResult.saved || EditResult.ignored => null,
    EditResult.lineChanged =>
      'Not saved: this line changed or is gone. The list was refreshed.',
    EditResult.ambiguous =>
      'Not saved: the note changed and has identical lines, so Handle '
          "can't tell which you meant. The list was refreshed. Try again.",
    EditResult.noteMissing =>
      'Not saved: the note is gone. The list was refreshed.',
    EditResult.notUtf8 =>
      "Not saved: the note isn't valid UTF-8, so Handle won't change it.",
    EditResult.repeats => repeating,
    EditResult.unsafe =>
      "Not saved: Handle can't make this change safely. Do it in Obsidian.",
    EditResult.hasLinesBelow =>
      'Not deleted: other lines belong to this one. Delete it in Obsidian.',
    EditResult.notOneMemo =>
      'Not saved: part of this would not stay in the memo, or would count as '
          'a todo or event. Change the wording, or do it in Obsidian.',
    EditResult.endsInCode =>
      'Not saved: $path ends inside a code block, so the new line would not '
          'count. '
          'Close the code block in Obsidian first.',
    EditResult.readFailed => "Not saved: couldn't read the note.",
    EditResult.backupFailed =>
      "Not saved: couldn't make a backup first. Is the phone full?",
    EditResult.writeFailed =>
      "Not saved: couldn't write to the note. It is unchanged.",
    EditResult.changedMeanwhile =>
      'Another app changed $path at the same moment, so Handle left it as it '
          'is. Check it in Obsidian.',
    EditResult.restored =>
      'Not saved: writing went wrong, so the original note was put back.',
    EditResult.notRestored =>
      'Writing to $path went wrong and Handle could not put the original '
          'back. It will try again when you refresh. The original is in '
          'Backups.',
  };

  /// As [edit], for a new todo, event or memo. The text is still in the add box.
  static String? notAdded(EditResult result, String path) => switch (result) {
    EditResult.lineChanged =>
      'Not saved: another app changed $path at the same moment. Try again.',
    EditResult.noteMissing =>
      'Not saved: $path has just been removed. Try again.',
    EditResult.changedMeanwhile =>
      'Another app changed $path at the same moment, and the new line is not '
          'in it. Try again.',
    _ => edit(result, path),
  };

  static String recovery(String path, Recovery result) => switch (result) {
    Recovery.repaired =>
      '$path: the original was put back. Make the '
          'change again.',
    Recovery.changedSince =>
      '$path: the note has changed since, so Handle left it alone. Check it '
          'in Obsidian.',
    Recovery.missing =>
      "$path: the note isn't in this folder, so Handle couldn't check it.",
    Recovery.failed =>
      "$path: Handle couldn't repair it. It will try again when you "
          'refresh.',
    Recovery.badRecord =>
      'The record of an interrupted change was damaged, so Handle does not '
          'know which note it was. Any copy it made is in Backups.',
  };
}
