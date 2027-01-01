// kalender still uses Flutter's old Material library, so it needs its theme.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as old;
import 'package:kalender/kalender.dart';
import 'package:material_ui/material_ui.dart';

import 'core/event_line.dart';
import 'core/note.dart';
import 'core/todo_line.dart';
import 'strings.dart';

/// When a new event would start. No [start] means no particular time.
typedef Slot = ({String date, int? start});

enum CalendarMode { month, week, day }

/// Month, week and day views of [events]. It only shows them: nothing here can
/// be dragged or resized.
class CalendarView extends StatefulWidget {
  const CalendarView({
    required this.events,
    required this.now,
    required this.onOpen,
    required this.onAdd,
    this.active = true,
    super.key,
  });
  final List<Event> events;

  /// Whether it is on screen, and so gets the Back button.
  final bool active;
  final DateTime Function() now;
  final void Function(Event event) onOpen;

  /// Called for a long press on an empty time.
  final void Function(Slot slot) onAdd;
  @override
  State<CalendarView> createState() => CalendarViewState();
}

class CalendarViewState extends State<CalendarView> {
  final _events = DefaultEventsController();
  late final _views = {
    CalendarMode.month: MonthViewConfiguration.singleMonth(
      displayRange: _range,
      nowCallback: _now,
      initialDateTime: _now(),
    ),
    CalendarMode.week: MultiDayViewConfiguration.week(
      displayRange: _range,
      nowCallback: _now,
      initialTimeOfDay: const KalenderTime(hour: 6, minute: 40),
    ),
    CalendarMode.day: MultiDayViewConfiguration.singleDay(
      displayRange: _range,
      nowCallback: _now,
      initialTimeOfDay: const KalenderTime(hour: 6, minute: 40),
    ),
  };
  late final _calendar = KalenderController(
    viewConfiguration: _views[CalendarMode.month]!,
  );
  CalendarMode _mode = CalendarMode.month;

  /// The view a day was opened from, for the Back button.
  CalendarMode? _from;
  List<Event> _shown = const [];
  late Duration _zone;

  static final _range = KalenderDateTimeRange(
    start: DateTime(2000),
    end: DateTime(2101),
  );

  DateTime _now() => widget.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CalendarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Notes that weren't read again keep the same events.
    final events = widget.events;
    var same = events.length == _shown.length && _now().timeZoneOffset == _zone;
    for (var i = 0; same && i < events.length; i++) {
      same = identical(events[i], _shown[i]);
    }
    if (!same) _load();
  }

  void _load() {
    _shown = widget.events;
    _zone = _now().timeZoneOffset;
    _events.replaceEvents([for (final e in _shown) _Entry(e)]);
  }

  @override
  void dispose() {
    _calendar.dispose();
    _events.dispose();
    super.dispose();
  }

  /// The day a new event is for: today if it is in view, or the first day.
  Slot get slot {
    final range = _calendar.floatingVisibleRange.value;
    final now = _now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final from = _mode == CalendarMode.month
        ? range.dominantMonthDate
        : range.start;
    final first = DateTime.utc(from.year, from.month, from.day);
    final to = _mode == CalendarMode.month
        ? DateTime.utc(from.year, from.month + 1)
        : DateTime.utc(range.end.year, range.end.month, range.end.day);
    final here = !today.isBefore(first) && today.isBefore(to);
    return (date: isoDate(here ? today : first), start: null);
  }

  /// Shows [day], or else today if it was in view.
  void _show(CalendarMode mode, [DateTime? day]) {
    final from = day == null || mode == _mode ? null : _mode;
    day ??= DateTime.parse(slot.date);
    setState(() {
      _from = from;
      _mode = mode;
    });
    _calendar.viewConfiguration = _views[mode]!;
    // Once the new view is there.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _calendar.jumpToDate(day!);
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _calendar.openDayOverlay,
    builder: (context, list, child) => PopScope(
      canPop: !widget.active || (_from == null && list == null),
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (list != null) return _calendar.hideDayOverlay();
        if (_from case final from?) _show(from);
      },
      child: child!,
    ),
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        _bar(context),
        Expanded(
          child: old.Theme(
            data: old.ThemeData(
              colorScheme:
                  old.ColorScheme.fromSeed(
                    seedColor: scheme.primary,
                    brightness: scheme.brightness,
                  ).copyWith(
                    primary: scheme.primary,
                    onPrimary: scheme.onPrimary,
                    primaryContainer: scheme.primaryContainer,
                    onPrimaryContainer: scheme.onPrimaryContainer,
                    surface: scheme.surface,
                    onSurface: scheme.onSurface,
                    outlineVariant: scheme.outlineVariant,
                  ),
            ),
            child: old.Material(color: scheme.surface, child: _body(context)),
          ),
        ),
      ],
    );
  }

  Widget _bar(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
    child: Row(
      children: [
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: _calendar.floatingVisibleRange,
            builder: (context, range, _) {
              final shown = _mode == CalendarMode.day
                  ? range.start
                  : range.dominantMonthDate;
              final date = DateTime(shown.year, shown.month, shown.day);
              // Shrinks rather than breaking a word when text is large.
              return FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _mode == CalendarMode.day
                      ? S.day(isoDate(date))
                      : MaterialLocalizations.of(context).formatMonthYear(date),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              );
            },
          ),
        ),
        IconButton(
          tooltip: S.goToToday,
          onPressed: () => _calendar.animateToDate(_now()),
          icon: const Icon(Icons.today),
        ),
        SegmentedButton<CalendarMode>(
          showSelectedIcon: false,
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          segments: [
            for (final mode in CalendarMode.values)
              ButtonSegment(value: mode, label: Text(S.mode(mode))),
          ],
          selected: {_mode},
          onSelectionChanged: (chosen) => _show(chosen.single),
        ),
      ],
    ),
  );

  Widget _body(BuildContext context) {
    final overlays = OverlayBuilders(
      multiDayPortalOverlayButtonStringBuilder: (_, hidden) => '+$hidden',
    );
    const order = _ByTime();
    // Room for one line at the phone's text size.
    final line = MediaQuery.textScalerOf(context).scale(11) * 1.2 + 6;
    final bars = TileComponents(tileBuilder: (_, e, _) => _tile(context, e));
    return KalenderView(
      eventsController: _events,
      kalenderController: _calendar,
      // Only the event form changes notes.
      interaction: KalenderInteraction(
        allowResizing: false,
        allowRescheduling: false,
        allowEventCreation: false,
      ),
      callbacks: KalenderCallbacks(
        onEventTapped: (e) => widget.onOpen((e as _Entry).event),
        onTapped: (day) {
          if (_mode == CalendarMode.month) _show(CalendarMode.day, day);
        },
        onLongPressed: (at) => widget.onAdd((
          date: isoDate(at),
          start: _mode == CalendarMode.month ? null : at.hour * 60,
        )),
        dateLabel: GestureCallbacks(
          onTap: (detail) => _show(CalendarMode.day, detail.date),
        ),
      ),
      components: KalenderComponents(
        overlayBuilders: overlays,
        monthComponents: MonthComponents(
          headerComponents: MonthHeaderComponents(
            weekDayHeaderStringBuilder: (_, day) => S.weekday(day.weekday),
          ),
        ),
        multiDayComponents: MultiDayComponents(
          headerComponents: MultiDayHeaderComponents(
            dayHeaderStringBuilder: (_, day) => S.weekday(day.weekday),
            weekNumberBuilder: (_, _) => const SizedBox(),
          ),
          bodyComponents: MultiDayBodyComponents(
            timelineStringBuilder: (_, time) =>
                time.minute == 0 ? clock(time.hour * 60) : '',
          ),
        ),
      ),
      views: [
        MonthViewParts(
          body: MonthBody(
            tileComponents: bars,
            configuration: MonthBodyConfiguration(
              multiDayLayoutStrategy: order,
              tileHeight: line,
            ),
          ),
        ),
        MultiDayViewParts(
          header: MultiDayHeader(
            tileComponents: bars,
            configuration: MultiDayHeaderConfiguration(
              multiDayLayoutStrategy: order,
              tileHeight: line + 2,
              maximumNumberOfVerticalEvents: 4,
            ),
          ),
          body: MultiDayBody(
            tileComponents: TileComponents(
              tileBuilder: (_, e, _) => _tile(context, e, tall: true),
            ),
            configuration: MultiDayBodyConfiguration(
              eventLayoutStrategy: const EventLayoutStrategy.sideBySide(),
              minimumTileHeight: line,
            ),
          ),
        ),
      ],
    );
  }

  Widget _tile(BuildContext context, KalenderEvent entry, {bool tall = false}) {
    final event = (entry as _Entry).event.parsed;
    final scheme = Theme.of(context).colorScheme;
    final title = event.title.isEmpty ? S.noText : event.title;
    final time = _mode == CalendarMode.day && event.when.start != null
        ? '${S.time(event.when)}  '
        : '';
    // A bar for whole days, and a lighter one for events with a time.
    final whole = entry.isAllDay || entry.days > 1;
    return Container(
      margin: const EdgeInsets.all(0.5),
      padding: EdgeInsets.symmetric(horizontal: 3, vertical: tall ? 1 : 0),
      alignment: tall ? Alignment.topLeft : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: whole ? scheme.primary : scheme.primaryContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '$time$title',
        maxLines: tall ? null : 1,
        softWrap: tall,
        overflow: tall ? TextOverflow.fade : TextOverflow.clip,
        style: TextStyle(
          color: whole ? scheme.onPrimary : scheme.onPrimaryContainer,
          fontSize: 11,
          height: 1.2,
        ),
      ),
    );
  }
}

/// An event as kalender wants it: with an end just after its last moment.
class _Entry extends KalenderEvent {
  _Entry._(this.event, DateTime start, DateTime end)
    : super(
        start: start,
        end: end,
        isAllDay: event.parsed.when.start == null,
        interaction: EventInteraction.allowNone(),
      );

  factory _Entry(Event event) {
    final (start, end) = spanOf(event.parsed.when);
    return _Entry._(event, start, end);
  }

  final Event event;

  /// How many days it touches.
  late final int days = () {
    final (start, end) = spanOf(event.parsed.when);
    final last = end.subtract(const Duration(microseconds: 1));
    return DateTime.utc(
          last.year,
          last.month,
          last.day,
        ).difference(DateTime.utc(start.year, start.month, start.day)).inDays +
        1;
  }();

  @override
  _Entry copyWithData({required DateTime start, required DateTime end}) =>
      _Entry._(event, start, end);

  @override
  bool operator ==(Object other) =>
      super == other && other is _Entry && identical(other.event, event);
  @override
  int get hashCode => Object.hash(super.hashCode, identityHashCode(event));
}

/// When an event starts and stops, in the phone's time. The end isn't part of
/// it. An event without a length gets one minute, or it couldn't be shown.
(DateTime, DateTime) spanOf(When when) {
  DateTime at(String date, int days, int minutes) {
    final d = DateTime.parse(date);
    return DateTime(d.year, d.month, d.day + days, 0, minutes);
  }

  final last = when.until ?? when.date;
  final start = at(when.date, 0, when.start ?? 0);
  final end = when.start == null || (when.end == null && when.until != null)
      ? at(last, 1, 0)
      : at(last, 0, when.end ?? when.start!);
  final least = start.add(const Duration(minutes: 1));
  return (start, end.isBefore(least) ? least : end);
}

/// Long events first, so their bars stay on top, then by time.
class _ByTime extends MultiDayLayoutStrategy {
  const _ByTime();

  static int _compare(KalenderEvent a, KalenderEvent b) {
    a as _Entry;
    b as _Entry;
    if (a.days != b.days) return b.days - a.days;
    if (a.isAllDay != b.isAllDay) return a.isAllDay ? -1 : 1;
    final byStart = a.start.compareTo(b.start);
    return byStart != 0
        ? byStart
        : a.event.parsed.title.compareTo(b.event.parsed.title);
  }

  @override
  MultiDayLayoutFrame generateFrame({
    required FloatingDateTimeRange visibleRange,
    required List<KalenderEvent> events,
    required TextDirection textDirection,
    required Location? location,
    required MultiDayLayoutFrameCache? cache,
  }) => defaultMultiDayFrameGenerator(
    visibleRange: visibleRange,
    events: events,
    textDirection: textDirection,
    location: location,
    cache: cache,
    eventComparator: _compare,
  );

  @override
  bool operator ==(Object other) => other is _ByTime;
  @override
  int get hashCode => (_ByTime).hashCode;
}
