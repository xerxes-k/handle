import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'add_sheet.dart';
import 'android_reminders.dart';
import 'android_report.dart';
import 'android_vault.dart';
import 'backups_page.dart';
import 'calendar_view.dart';
import 'core/backups.dart';
import 'core/due_reminders.dart';
import 'core/event_line.dart';
import 'core/links.dart';
import 'core/memo_lines.dart';
import 'core/note.dart';
import 'core/report.dart';
import 'core/sections.dart';
import 'core/todo_line.dart';
import 'core/vault.dart';
import 'core/vault_files.dart';
import 'date_dialog.dart';
import 'event_dialogs.dart';
import 'event_page.dart';
import 'event_sheet.dart';
import 'link_dialog.dart';
import 'memo_sheet.dart';
import 'reminder_dialog.dart';
import 'report_page.dart';
import 'strings.dart';
import 'todo_row.dart';

class Home extends StatefulWidget {
  const Home({this.now = DateTime.now, super.key});
  final DateTime Function() now;
  @override
  State<Home> createState() => _HomeState();
}

enum _Tab { todos, calendar, memos }

class _HomeState extends State<Home> {
  Vault? _vault;
  AndroidVault? _files;
  Backups? _backups;
  Draft? _draft, _memoDraft;
  EventDraft? _eventDraft;
  String? _folder;

  /// Replaces the list when there is no usable folder.
  String? _problem;
  ScanResult? _scan;
  Duration? _first, _again;
  bool _scanning = true;

  /// False if notes are read slowly because a permission is off.
  bool? _allFiles;

  /// The morning notification. Null until Android has answered.
  ReportState? _report;

  /// Null until Android has answered.
  ReminderState? _reminders;

  /// The reminder that was tapped, until the notes have been read.
  String? _wanted;

  /// The page that the last tapped reminder opened.
  Route<void>? _wantedPage;

  /// The notification was tapped before the vault was opened.
  bool _wantsReport = false;

  /// The report and what was opened from it, to start over at the next tap.
  final _reportRoutes = <Route<void>>[];

  /// Whether the last reading failed, so that what is shown may be old.
  bool _failed = false;

  /// Notes other apps have just changed. Null stands for anything.
  final _changed = <String?>{};
  Timer? _changes;

  Timer? _midnight;
  late final AppLifecycleListener _lifecycle;

  /// Changes being saved. The folder can't be changed until they are done.
  int _saving = 0;

  /// Sections folded away, to reach the ones below.
  final _folded = <Section>{};

  /// Rows tapped a moment ago. A double tap must not tick and then untick.
  final _resting = <(String, int)>{};

  /// The calendar is only built once it has been opened, and then kept.
  bool _calendarOpened = false;
  _Tab _tab = _Tab.todos;
  bool get _onCalendar => _tab == _Tab.calendar;
  final _calendar = GlobalKey<CalendarViewState>();

  /// Changes with every [setState], for screens on top of this one.
  final _version = ValueNotifier(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _version.value++;
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _resumed);
    AndroidVault.listen(_noteChanged);
    AndroidReport.listen(_openReport);
    AndroidReminders.listen(_reminderTapped);
    _waitForMidnight();
    unawaited(_start());
    unawaited(_startReport());
  }

  @override
  void dispose() {
    AndroidVault.listen(null);
    AndroidReport.listen(null);
    AndroidReminders.listen(null);
    _changes?.cancel();
    _midnight?.cancel();
    _lifecycle.dispose();
    _version.dispose();
    super.dispose();
  }

  /// Sections depend on the date, so show them again when it changes.
  void _waitForMidnight() {
    _midnight?.cancel();
    final now = widget.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now) + const Duration(seconds: 1), () {
      setState(() {});
      _waitForMidnight();
    });
  }

  /// Notes, the date and the time zone may all have changed meanwhile.
  void _resumed() {
    _waitForMidnight();
    setState(() {});
    unawaited(_askReport(AndroidReport.state));
    if (!_scanning && _saving == 0) unawaited(_refresh());
  }

  /// One save causes several reports, so wait a moment and read once.
  void _noteChanged(String? path) {
    _changed.add(path);
    _changes ??= Timer(const Duration(milliseconds: 150), () {
      _changes = null;
      unawaited(_readChanged());
    });
  }

  Future<void> _readChanged() async {
    final paths = _changed.whereType<String>().toList();
    final all = _changed.length > paths.length;
    _changed.clear();
    final vault = _vault;
    if (vault == null) return;
    try {
      if (all) return await _refresh();
      await vault.update(paths);
      if (!mounted || vault != _vault) return;
      setState(() {});
      unawaited(_checkReminders());
    } on VaultLost {
      _lost(vault);
    }
  }

  Future<void> _start() async {
    try {
      final folder = await AndroidVault.saved();
      if (folder == null) return _stop(S.welcome);
      await _open(folder);
    } catch (_) {
      _stop(S.scanFailed);
    }
  }

  Future<void> _pick() async {
    try {
      final folder = await AndroidVault.pick();
      if (folder != null && mounted) await _open(folder);
    } on NotOnDevice {
      _say(S.notOnDevice);
    } catch (_) {
      _say(S.pickFailed);
    }
  }

  Future<void> _open(AndroidVault folder) async {
    final private = await AndroidVault.backupDir();
    final backups = Backups(private);
    final vault = Vault(folder, backups, now: widget.now);
    if (!mounted) return;
    setState(() {
      _vault = vault;
      _files = folder;
      _backups = backups;
      _draft ??= Draft(File('${private.path}/draft'))..load();
      _memoDraft ??= Draft(File('${private.path}/memo-draft'))..load();
      _eventDraft ??= EventDraft(File('${private.path}/event-draft'));
      _folder = folder.name;
      _problem = _scan = _first = _again = null;
      _failed = false;
      _scanning = true;
    });
    if (_wantsReport) _openReport();
    // Not over the welcome screen, where it would come out of nowhere.
    unawaited(_askReport(() => AndroidReport.ask(first: true)));
    try {
      _tellRepairs(await vault.recover());
    } on VaultLost {
      return _lost(vault);
    } catch (_) {
      _say(S.scanFailed);
    }
    await _refresh();
  }

  Future<void> _startReport() async {
    await _askReport(
      () => AndroidReport.start(title: S.reportReady, channel: S.report),
    );
    try {
      if (await AndroidReport.tapped()) _openReport();
    } catch (_) {
      // The report can still be opened from the bar.
    }
    try {
      await AndroidReminders.start();
      final key = await AndroidReminders.tapped();
      if (key != null) _reminderTapped(key);
    } catch (_) {
      // The item can still be found in the lists.
    }
  }

  /// Shows and plans the reminders in the notes as they were last read.
  Future<void> _checkReminders() async {
    final vault = _vault;
    // Before the first reading, all of them would seem to be gone.
    if (vault == null || _scan == null) return;
    try {
      final state = await AndroidReminders.check(vault, widget.now());
      if (mounted && vault == _vault && state != _reminders) {
        setState(() => _reminders = state);
      }
    } catch (_) {
      // Android still has the last plan.
    }
  }

  void _reminderTapped(String key) {
    _wanted = key;
    // With what is in the notes now. The first reading does this by itself.
    if (_scan != null) unawaited(_refresh());
  }

  void _openWanted(Vault vault) {
    final key = _wanted;
    if (key == null) return;
    _wanted = null;
    // Taps don't pile up pages.
    final old = _wantedPage;
    if (old != null && old.isActive) Navigator.removeRoute(context, old);
    _wantedPage = null;
    switch (findReminded(key, vault.todos, vault.events)) {
      case final Event event:
        _wantedPage = _openEvent(event);
      case final Todo todo:
        _wantedPage = _openTodo(todo);
      case _:
        unawaited(_tell(S.reminders, S.reminderGone));
    }
  }

  /// [last] as it is now. Null if it was reworded or is gone.
  Todo? _sameTodo(Vault vault, Todo last) {
    Todo? found;
    for (final t in vault.todos) {
      if (t.path != last.path || t.parsed.text != last.parsed.text) continue;
      if (found == null ||
          (t.line - last.line).abs() < (found.line - last.line).abs()) {
        found = t;
      }
    }
    return found;
  }

  /// One todo on a page of its own.
  Route<void> _openTodo(Todo todo) {
    var last = todo;
    final route = _live(() {
      final vault = _vault;
      if (vault == null) return _lostPage();
      final found = _sameTodo(vault, last);
      if (found != null) last = found;
      return Scaffold(
        appBar: AppBar(title: const Text(S.todo)),
        body: ListView(
          children: [
            if (found == null)
              const ListTile(title: Text(S.reminderGone))
            else
              TodoDetails(
                todo: found,
                title: S.todoTitle(found, vault.eventIndex),
                events: _eventsFor(found, vault.eventIndex),
                onTick: () => _tap(last),
                onDate: () => _changeDate(last),
                onRemind: () => _remind(last),
                onNote: () => _openNote(last.path),
                onEvent: _openEvent,
                onLink: (name) async {
                  final linked = await _linkEvent(last, name);
                  if (linked == null || !mounted) return;
                  last = linked;
                  _version.value++;
                },
              ),
          ],
        ),
      );
    });
    unawaited(Navigator.push(context, route));
    return route;
  }

  /// The events [todo] belongs to. [here] is the one whose page is open.
  List<TodoEvent> _eventsFor(Todo todo, EventIndex events, {Event? here}) {
    final names = linksIn(todo.raw);
    return [
      for (final e in events.of(todo))
        (
          event: e,
          name: switch (events.nameOf(e)) {
            final name? when names.contains(name.toLowerCase()) => name,
            _ => null,
          },
          here: e.path == here?.path && e.raw == here?.raw,
        ),
    ];
  }

  /// Asks for an event to link [todo] to, instead of the one named [from]. Gives
  /// the todo as it is then, or null if nothing was changed.
  Future<Todo?> _linkEvent(Todo todo, String? from) async {
    final vault = _vault;
    final choice = await _pickEvent();
    if (choice == null || !mounted || vault == null || vault != _vault) {
      return null;
    }
    final to = choice.name;
    if (from == null && to == null) return null;
    final line = todo.parsed.withEvent(
      from: from,
      to: to,
      hidden: vault.eventIndex.hidden(todo),
    );
    if (!await _change(
      todo,
      (vault) => vault.setEvent(todo, from: from, to: to),
    )) {
      return null;
    }
    Todo? found;
    for (final t in vault.todos) {
      if (t.path != todo.path || t.raw != line) continue;
      if (found == null ||
          (t.line - todo.line).abs() < (found.line - todo.line).abs()) {
        found = t;
      }
    }
    return found;
  }

  Future<void> _remind(Item item) async {
    final vault = _vault;
    final choice = await showReminderDialog(
      context,
      now: widget.now,
      when: item.when,
      current: item.reminder,
      canRemove: item.reminder != null || item.oddReminder != null,
    );
    if (choice == null || !mounted || vault != _vault) return;
    final set = await _change(
      item,
      (vault) => vault.setReminder(item, choice.reminder),
    );
    if (!set || choice.reminder == null) return;
    await _checkReminders();
    if (_reminders?.allowed == false) _allowNotifications();
  }

  /// Keeps what Android says about the notification.
  Future<void> _askReport(Future<ReportState> Function() ask) async {
    try {
      final state = await ask();
      if (mounted) setState(() => _report = state);
    } catch (_) {
      // The settings say so if it never answered.
    }
  }

  void _openReport() {
    if (!mounted) return;
    if (_vault == null) {
      _wantsReport = _problem == null;
      return;
    }
    _wantsReport = false;
    for (final old in _reportRoutes) {
      if (old.isActive) Navigator.removeRoute(context, old);
    }
    _reportRoutes.clear();
    _pushReport(() {
      final vault = _vault, now = widget.now();
      if (vault == null) return _lostPage();
      return ReportPage(
        days: _scan == null ? null : _days(vault, now),
        reading: _scanning,
        changed: vault.lastChange,
        warnings: _warnings(),
        failed: _failed && !_scanning,
        titleOf: (todo) => S.todoTitle(todo, vault.eventIndex),
        onDay: _openDay,
        onEvent: _openEvent,
        onRefresh: _refresh,
        onSettings: _openReportSettings,
      );
    });
  }

  void _pushReport(Widget Function() page) {
    final route = _live(page);
    _reportRoutes.add(route);
    unawaited(Navigator.push(context, route));
  }

  /// A page that follows every change.
  Route<void> _live(Widget Function() page) => MaterialPageRoute<void>(
    builder: (_) =>
        ListenableBuilder(listenable: _version, builder: (_, _) => page()),
  );

  Widget _lostPage() => Scaffold(
    appBar: AppBar(),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(_problem ?? S.lost, textAlign: TextAlign.center),
      ),
    ),
  );

  List<ReportDay> _days(Vault vault, DateTime now) => makeReport(
    vault.todos,
    vault.events,
    isoDate(now),
    minute: now.hour * 60 + now.minute,
  );

  void _openDay(String date) {
    // Ticked here, so they stay in view and can be unticked.
    final shown = <(String, int)>{};
    _pushReport(() {
      final vault = _vault;
      if (vault == null) return _lostPage();
      final day = _days(
        vault,
        widget.now(),
      ).where((d) => d.date == date).firstOrNull;
      final open = day?.todos ?? const <Todo>[];
      shown.addAll([for (final t in open) (t.path, t.line)]);
      return DayPage(
        date: date,
        events: day?.events ?? const [],
        todos: [
          ...open,
          for (final t in vault.todos)
            if (t.parsed.done &&
                shown.contains((t.path, t.line)) &&
                vault.tickedHere.contains((t.path, t.raw)))
              t,
        ],
        row: (todo, {required first, required last}) =>
            _row(todo, vault.eventIndex, first: first, last: last),
        onEvent: _openEvent,
      );
    });
  }

  void _openReportSettings() => _pushReport(
    () => ReportSettings(
      state: _report,
      onSet: ({required on, required minutes}) => unawaited(
        _askReport(() => AndroidReport.set(on: on, minutes: minutes)),
      ),
      onAllow: _allowNotifications,
    ),
  );

  void _allowNotifications() =>
      unawaited(_askReport(AndroidReport.ask).then((_) => _checkReminders()));

  /// What may be wrong with what is shown.
  List<Widget> _warnings() {
    final unreadable = _vault?.unreadable ?? const [];
    return [
      ?_reportWarning(),
      for (final text in [
        if (_failed && !_scanning) S.oldList,
        if (unreadable.isNotEmpty) S.unreadable(unreadable),
      ])
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            text,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ];
  }

  /// Says that no notification can come, if that is so.
  Widget? _reportWarning() {
    final report = _report, reminders = _reminders;
    final noReport = report != null && report.on && !report.allowed;
    final noReminders =
        reminders != null && reminders.any && !reminders.allowed;
    if (!noReport && !noReminders) return null;
    return ListTile(
      title: Text(
        !noReminders
            ? S.notAllowed
            : noReport
            ? S.nothingAllowed
            : S.remindersNotAllowed,
      ),
      trailing: TextButton(
        onPressed: _allowNotifications,
        child: const Text(S.allowNotifications),
      ),
    );
  }

  void _tellRepairs(List<(String, Recovery)> repairs) {
    if (repairs.isEmpty) return;
    unawaited(
      _tell(
        S.repairTitle,
        [for (final (path, r) in repairs) S.recovery(path, r)].join('\n\n'),
      ),
    );
  }

  Future<void> _refresh() async {
    final vault = _vault;
    if (vault == null) return;
    setState(() => _scanning = true);
    try {
      final allFiles = await AndroidVault.allFiles();
      final result = await vault.scan();
      if (!mounted || vault != _vault) return;
      setState(() {
        _scan = result;
        _failed = false;
        _allFiles = allFiles;
        if (_first == null) {
          _first = result.time;
        } else {
          _again = result.time;
        }
      });
      _tellRepairs(result.repairs);
      _openWanted(vault);
      unawaited(_checkReminders());
    } on VaultLost {
      _lost(vault);
    } catch (_) {
      if (vault == _vault) {
        _failed = true;
        // Not out of nowhere, at some later reading.
        _wanted = null;
      }
      _say(S.scanFailed);
    } finally {
      // Another folder may have been picked, and still be busy.
      if (mounted && (vault == _vault || _vault == null)) {
        setState(() => _scanning = false);
      }
    }
  }

  Future<void> _tap(Todo todo) async {
    final row = (todo.path, todo.line);
    if (!_resting.add(row)) return;
    Timer(const Duration(milliseconds: 600), () => _resting.remove(row));
    await _change(todo, (vault) => vault.setDone(todo, !todo.parsed.done));
  }

  Future<void> _changeDate(Todo todo) async {
    final vault = _vault;
    final choice = await showDateDialog(
      context,
      today: widget.now(),
      current: todo.parsed.due,
    );
    if (choice == null || !mounted || vault != _vault) return;
    await _change(todo, (vault) => vault.setDue(todo, choice.date));
  }

  /// Makes a change and says what went wrong. True if it was saved.
  Future<bool> _change(
    Item item,
    Future<EditResult> Function(Vault vault) change,
  ) async {
    final vault = _vault;
    if (vault == null) return false;
    setState(() => _saving++);
    try {
      final result = await change(vault);
      if (!mounted || vault != _vault) return false;
      if (result == EditResult.saved) {
        setState(() {});
        unawaited(_checkReminders());
        return true;
      }
      final message = S.edit(result, item.path);
      if (message == null) return false;
      if (result == EditResult.notRestored ||
          result == EditResult.changedMeanwhile) {
        unawaited(_tell(S.attentionTitle, message));
      } else {
        _say(message);
      }
      if (result != EditResult.repeats) await _refresh();
    } on VaultLost {
      _lost(vault);
    } catch (_) {
      _say(S.scanFailed);
    } finally {
      if (mounted) setState(() => _saving--);
    }
    return false;
  }

  Future<void> _add() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => AddSheet(
      draft: _draft!,
      now: widget.now,
      onAdd: (text, due, event) => _save(
        Vault.todoFile,
        (vault) => vault.add(text, due: due, event: event),
      ),
      pickEvent: _pickEvent,
    ),
  );

  /// Adds a line to [path]. Gives null if it was saved, or what went wrong.
  Future<String?> _save(
    String path,
    Future<EditResult> Function(Vault vault) add,
  ) async {
    final result = await _try(add);
    if (result == null) return S.lost;
    if (result != EditResult.saved) return S.notAdded(result, path);
    _say(S.addedTo(path));
    return null;
  }

  /// For a form, which stays open and shows what went wrong itself. Null if the
  /// vault is gone.
  Future<EditResult?> _try(
    Future<EditResult> Function(Vault vault) change,
  ) async {
    final vault = _vault;
    if (vault == null) return null;
    setState(() => _saving++);
    try {
      final result = await change(vault);
      unawaited(result == EditResult.saved ? _checkReminders() : _refresh());
      return result;
    } on VaultLost {
      _lost(vault);
      return null;
    } catch (_) {
      return EditResult.readFailed;
    } finally {
      if (mounted) setState(() => _saving--);
    }
  }

  Future<({String? name})?> _pickEvent() async {
    final vault = _vault;
    if (vault == null) return null;
    final choice = await showEventPicker(
      context,
      events: vault.events,
      today: isoDate(widget.now()),
    );
    if (choice == null || !mounted || vault != _vault) return null;
    final event = choice.event;
    if (event == null) return (name: null);
    final name = await _nameOf(event);
    return name == null ? null : (name: name);
  }

  /// The event's name. Without one, asks for it and puts it in the note.
  Future<String?> _nameOf(Event event) async {
    final vault = _vault;
    if (vault == null) return null;
    final events = vault.events;
    final known = nameOf(event, events);
    if (known != null) return known;
    if (event.parsed.names.isNotEmpty) {
      unawaited(_tell(S.nameEvent, S.cannotName));
      return null;
    }
    final name = await showNameDialog(context, event: event, events: events);
    if (name == null || !mounted || vault != _vault) return null;
    final result = await _try((vault) => vault.nameEvent(event, name));
    if (result == EditResult.saved) return name;
    // Not at the bottom of the screen: a form may cover it.
    final problem = result == null ? S.lost : S.edit(result, event.path);
    if (problem != null) unawaited(_tell(S.nameEvent, problem));
    return null;
  }

  /// Asks for a note or an event to link to. An event without a name gets one.
  Future<String?> _pickLink() async {
    final vault = _vault;
    if (vault == null) return null;
    final choice = await showLinkPicker(
      context,
      events: vault.events,
      paths: vault.paths,
      today: isoDate(widget.now()),
    );
    if (choice == null || !mounted || vault != _vault) return null;
    final event = choice.event;
    if (event == null) return choice.link;
    final name = await _nameOf(event);
    return name == null ? null : '[[$name]]';
  }

  Future<void> _memoSheet(
    String title,
    String text,
    SaveMemo save, {
    Draft? draft,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // Clear of the status bar, however long the memo is.
    useSafeArea: true,
    builder: (_) => MemoSheet(
      title: title,
      text: text,
      draft: draft,
      onSave: save,
      pickLink: _pickLink,
    ),
  );

  /// [event] is the name of the event it is for. A half-typed memo gets its
  /// link too.
  Future<void> _addMemo({String? event}) async {
    final draft = _memoDraft!, before = draft.text;
    if (event != null && !linksIn(draft.text).contains(event.toLowerCase())) {
      draft.text = '${draft.text.trimRight()} [[$event]]';
    }
    final opened = draft.text;
    await _memoSheet(
      S.newMemo,
      draft.text,
      draft: draft,
      (text) => _save(Vault.memoFile, (vault) => vault.addMemo(text)),
    );
    // Nothing typed, so the next new memo needn't be for this event.
    if (event != null && draft.text == opened) {
      draft
        ..text = before
        ..save();
    }
  }

  void _editMemo(Memo memo) => unawaited(
    _memoSheet(S.editMemo, memo.text, (text) async {
      final result = await _try((vault) => vault.changeMemo(memo, text));
      return switch (result) {
        null => S.lost,
        EditResult.lineChanged || EditResult.ambiguous => S.memoChanged,
        _ => S.edit(result, memo.path),
      };
    }),
  );

  Future<void> _deleteMemo(Memo memo) async {
    if (!await _confirmDelete(S.deleteMemoTitle, memo.text)) return;
    if (await _change(memo, (vault) => vault.deleteMemo(memo))) {
      _say(S.memoDeleted);
    }
  }

  void _openLink(({String shown, String link}) link) {
    final vault = _vault;
    if (vault == null) return;
    final (:event, :note) = follow(link.link, vault.events, vault.paths);
    if (event != null) {
      _openEvent(event);
      return;
    }
    if (note != null) return unawaited(_openNote(note));
    _say(S.noTarget(link.shown));
  }

  /// [chosen] is a place pressed in the calendar. A half-typed event moves there.
  void _addEvent(Slot slot, {bool chosen = false}) {
    final now = widget.now();
    final soon = slot.date == isoDate(now) && now.hour < 23;
    final start = slot.start ?? (soon ? (now.hour + 1) * 60 : 540);
    final draft = _eventDraft!
      ..begin((
        date: slot.date,
        until: null,
        start: start,
        end: start + 60,
      ), move: chosen);
    unawaited(
      _eventSheet(
        S.newEvent,
        draft,
        (text, when) => _save(
          Vault.eventFile(when.date),
          (vault) => vault.addEvent(text, when),
        ),
      ),
    );
  }

  Future<void> _eventSheet(
    String title,
    EventDraft draft,
    SaveEvent save, {
    Event? event,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => EventSheet(
      title: title,
      draft: draft,
      now: widget.now,
      onSave: save,
      oddTime: event?.parsed.oddTime,
      suggest: (text, date) => text == event?.parsed.text
          ? null
          : otherName(text, date, _vault?.events ?? [], event),
    ),
  );

  Route<void> _openEvent(Event event) {
    // How to find it again, also after changes made here.
    var last = event;
    var isIt = (Event e) => e.raw == event.raw;
    Event? find() {
      Event? nearest;
      for (final e in _vault?.events ?? <Event>[]) {
        if (e.path != last.path || !isIt(e)) continue;
        if (nearest == null ||
            (e.line - last.line).abs() < (nearest.line - last.line).abs()) {
          nearest = e;
        }
      }
      return nearest;
    }

    void moved(Event from, String text, When when) {
      last = from;
      isIt = (e) => e.parsed.text == text && e.parsed.when == when;
      _version.value++;
    }

    late final Route<void> route;

    Future<void> edit(Event e) => _eventSheet(
      S.editEvent,
      EventDraft.of(e.parsed.text, e.parsed.when),
      event: e,
      (text, when) async {
        final result = await _try((vault) => vault.changeEvent(e, text, when));
        if (result == null) return S.lost;
        if (result != EditResult.saved && result != EditResult.ignored) {
          return S.edit(result, e.path);
        }
        moved(e, Vault.newText(e, text), when);
        return null;
      },
    );

    Future<void> delete(Event e) async {
      final about = '${e.parsed.title}\n${S.when(e.parsed.when)}\n${e.path}';
      if (!await _confirmDelete(S.deleteTitle, about)) return;
      if (!await _change(e, (vault) => vault.deleteEvent(e))) return;
      _say(S.deleted);
      // The user may have gone back meanwhile.
      if (mounted && route.isActive) Navigator.removeRoute(context, route);
    }

    Future<String?> nameFor(Event e) async {
      final name = await _nameOf(e);
      if (name == null || !mounted) return null;
      if (e.parsed.names.isEmpty) {
        moved(e, withName(e.parsed.text, name), e.parsed.when);
      }
      return name;
    }

    Future<void> remind(Event e) async {
      await _remind(e);
      // The line has changed, but not what it says.
      moved(e, e.parsed.text, e.parsed.when);
    }

    Future<void> addMemo(Event e) async {
      final name = await nameFor(e);
      if (name != null) await _addMemo(event: name);
    }

    Future<void> addTodo(Event e) async {
      final name = await nameFor(e);
      if (name == null) return;
      _draft!.event = name;
      await _add();
      // Nothing typed, so the next new todo needn't be for this event.
      if (_draft!.text.isEmpty) _draft!.clear();
    }

    Widget page() {
      final e = find();
      final todos = e == null ? <Todo>[] : todosOf(e, _vault?.todos ?? []);
      return EventPage(
        event: e,
        todos: [
          ...todos.where((t) => !t.parsed.done),
          ...todos.where((t) => t.parsed.done),
        ],
        row: (todo, {required first, required last}) =>
            _row(todo, _vault!.eventIndex, first: first, last: last, except: e),
        onEdit: edit,
        onDelete: delete,
        onOpenNote: (e) => _openNote(e.path),
        onAddTodo: addTodo,
        memos: e == null ? const [] : memosOf(e, _vault?.memos ?? []),
        memoRow: (memo) => _memoRow(memo, except: e!.parsed.names),
        onAddMemo: addMemo,
        onRemind: remind,
      );
    }

    route = MaterialPageRoute<void>(
      builder: (_) =>
          ListenableBuilder(listenable: _version, builder: (_, _) => page()),
    );
    unawaited(Navigator.push(context, route));
    return route;
  }

  Future<bool> _confirmDelete(String title, String about) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(about)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text(S.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text(S.delete),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _openNote(String path) async {
    try {
      await _files!.openInObsidian(path);
    } on NoObsidian {
      _say(S.noObsidian);
    } catch (_) {
      _say(S.openFailed);
    }
  }

  Future<void> _allowAllFiles() async {
    try {
      await AndroidVault.allowAllFiles();
    } catch (_) {
      _say(S.settingsFailed);
    }
  }

  /// Another folder may have been picked since [vault] was asked.
  void _lost(Vault vault) {
    if (vault == _vault) _stop(S.lost);
  }

  void _stop(String problem) {
    if (!mounted) return;
    setState(() {
      _problem = problem;
      _vault = null;
      _scanning = false;
    });
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 6)),
      );
  }

  Future<void> _tell(String title, String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(S.ok),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // The calendar scrolls by itself, so the bar needn't show it.
        notificationPredicate: (n) => !_onCalendar && n.depth == 0,
        title: Text(_folder ?? S.app),
        actions: [
          if (_vault != null) ...[
            IconButton(
              tooltip: S.report,
              onPressed: _openReport,
              icon: const Icon(Icons.wb_sunny_outlined),
            ),
            IconButton(
              tooltip: S.refresh,
              onPressed: _scanning ? null : _refresh,
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: S.changeFolder,
              onPressed: _scanning || _saving > 0 ? null : _pick,
              icon: const Icon(Icons.folder_open),
            ),
            IconButton(
              tooltip: S.backups,
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => BackupsPage(_backups!)),
              ),
              icon: const Icon(Icons.history),
            ),
          ],
        ],
      ),
      floatingActionButton: _vault == null || _scan == null
          ? null
          : FloatingActionButton(
              tooltip: switch (_tab) {
                _Tab.todos => S.newTodo,
                _Tab.calendar => S.newEvent,
                _Tab.memos => S.newMemo,
              },
              onPressed: switch (_tab) {
                _Tab.todos => _add,
                _Tab.calendar => () => _addEvent(_calendar.currentState!.slot),
                _Tab.memos => _addMemo,
              },
              child: const Icon(Icons.add),
            ),
      bottomNavigationBar: _vault == null || _scan == null
          ? null
          : NavigationBar(
              selectedIndex: _tab.index,
              onDestinationSelected: (i) => setState(() {
                _tab = _Tab.values[i];
                _calendarOpened = _calendarOpened || _onCalendar;
              }),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.check_box_outlined),
                  label: S.todos,
                ),
                NavigationDestination(
                  icon: Icon(Icons.calendar_month),
                  label: S.calendar,
                ),
                NavigationDestination(icon: Icon(Icons.notes), label: S.memos),
              ],
            ),
      body: _problem == null ? _content(context) : _noFolder(_problem!),
    );
  }

  Widget _noFolder(String problem) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(problem, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: _pick, child: const Text(S.pickFolder)),
        ],
      ),
    ),
  );

  Widget _content(BuildContext context) {
    final scan = _scan;
    if (scan == null) {
      return Center(
        child: _scanning
            ? const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text(S.reading),
                ],
              )
            : const Text(S.scanFailed),
      );
    }
    final events = _vault!.events;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 4,
          child: _scanning ? const LinearProgressIndicator() : null,
        ),
        if (_allFiles == false)
          ListTile(
            title: const Text(S.slow),
            trailing: TextButton(
              onPressed: _allowAllFiles,
              child: const Text(S.allow),
            ),
          ),
        ..._warnings(),
        Expanded(
          child: IndexedStack(
            index: _tab.index,
            sizing: StackFit.expand,
            children: [
              _list(_vault!.eventIndex),
              if (_calendarOpened)
                CalendarView(
                  key: _calendar,
                  events: events,
                  active: _onCalendar,
                  now: widget.now,
                  onOpen: _openEvent,
                  onAdd: (slot) => _addEvent(slot, chosen: true),
                )
              else
                const SizedBox(),
              _memoList(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _list(EventIndex events) {
    final all = _vault!.todos;
    final shown = [
      for (final t in all)
        if (!t.parsed.done || _vault!.tickedHere.contains((t.path, t.raw))) t,
    ];
    final open = all.where((t) => !t.parsed.done).length;
    final sections = inSections(shown, isoDate(widget.now()));
    final rows = <Object>[
      for (final MapEntry(key: section, value: todos) in sections.entries)
        if (todos.isNotEmpty) ...[
          (section, todos.where((t) => !t.parsed.done).length),
          if (!_folded.contains(section)) ...todos,
        ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(S.stats(_vault!.noteCount, open, _first!, _again)),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              // Room to scroll the last row clear of the add button.
              padding: const EdgeInsets.only(bottom: 88),
              itemCount: rows.isEmpty ? 1 : rows.length,
              itemBuilder: (context, i) =>
                  switch (rows.isEmpty ? S.noTodos : rows[i]) {
                    final Todo todo => _row(
                      todo,
                      events,
                      first: i == 0 || rows[i - 1] is! Todo,
                      last: i == rows.length - 1 || rows[i + 1] is! Todo,
                    ),
                    (final Section section, final int open) => _heading(
                      section,
                      open,
                    ),
                    final other => ListTile(title: Text('$other')),
                  },
            ),
          ),
        ),
      ],
    );
  }

  Widget _memoList() {
    final memos = _vault!.memos;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        // Room to scroll the last row clear of the add button.
        padding: const EdgeInsets.only(bottom: 88),
        itemCount: memos.isEmpty ? 1 : memos.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) => memos.isEmpty
            ? const ListTile(title: Text(S.noMemos))
            : _memoRow(memos[i]),
      ),
    );
  }

  /// Links to the names in [except] aren't offered.
  Widget _memoRow(Memo memo, {Set<String> except = const {}}) => ListTile(
    title: Text(
      showLinks(memo.text.substring(0, MemoLines.beforeId(memo.text))),
      maxLines: 12,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: Wrap(
      spacing: 16,
      children: [
        _link(memo.path, () => _openNote(memo.path)),
        for (final link in linksOf(memo.text))
          if (!linksIn('[[${link.link}]]').any(except.contains))
            _link(link.shown, () => _openLink(link)),
      ],
    ),
    onTap: () => _editMemo(memo),
    trailing: PopupMenuButton<void Function(Memo)>(
      tooltip: S.more,
      onSelected: (action) => action(memo),
      itemBuilder: (_) => [
        PopupMenuItem(value: _editMemo, child: const Text(S.editMemo)),
        PopupMenuItem(value: _deleteMemo, child: const Text(S.deleteMemo)),
      ],
    ),
  );

  Widget _heading(Section section, int open) {
    final folded = _folded.contains(section);
    return ListTile(
      title: Text(
        S.section(section, open),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      trailing: Icon(
        folded ? Icons.expand_more : Icons.expand_less,
        semanticLabel: folded ? S.unfold : S.fold,
      ),
      onTap: () => setState(() {
        if (!_folded.remove(section)) _folded.add(section);
      }),
    );
  }

  /// [first] and [last] are its place among
  /// the todos around it. [except] is the event whose page this is.
  Widget _row(
    Todo todo,
    EventIndex events, {
    required bool first,
    required bool last,
    Event? except,
  }) => TodoRow(
    todo: todo,
    title: S.todoTitle(todo, events),
    events: [
      for (final e in events.of(todo))
        if (!identical(e, except)) e,
    ],
    today: isoDate(widget.now()),
    first: first,
    last: last,
    onTap: () => _showTodo(todo, except),
    onTick: () => _tap(todo),
    onRemind: () => _remind(todo),
  );

  /// The whole todo in a panel, which follows changes to its note and closes
  /// when something in it is chosen.
  Future<void> _showTodo(Todo todo, Event? except) async {
    final vault = _vault;
    var last = todo;
    final chosen = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) {
        void close(VoidCallback action) {
          // A second quick tap mustn't close the screen below.
          if (ModalRoute.of(context)!.isCurrent) {
            Navigator.pop(context, action);
          }
        }

        return IgnoreDoubleTap(
          child: ListenableBuilder(
            listenable: _version,
            builder: (_, _) {
              final now = _vault;
              final found = now == null || now != vault
                  ? null
                  : _sameTodo(now, last);
              if (found == null) {
                return ListTile(title: Text(_problem ?? S.reminderGone));
              }
              last = found;
              return SafeArea(
                child: SingleChildScrollView(
                  child: TodoDetails(
                    todo: found,
                    title: S.todoTitle(found, now!.eventIndex),
                    events: _eventsFor(found, now.eventIndex, here: except),
                    onDate: () => close(() => _changeDate(found)),
                    onRemind: () => close(() => _remind(found)),
                    onNote: () => close(() => _openNote(found.path)),
                    onEvent: (e) => close(() => _openEvent(e)),
                    onLink: (name) => close(() => _linkEvent(found, name)),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
    if (mounted && vault == _vault) chosen?.call();
  }

  Widget _link(String text, VoidCallback? onPressed) => TextButton(
    style: TextButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size(48, 40),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      alignment: Alignment.centerLeft,
    ),
    onPressed: onPressed,
    child: Text(text),
  );
}
