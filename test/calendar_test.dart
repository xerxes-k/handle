import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handle/calendar_view.dart';
import 'package:handle/core/vault.dart';
import 'package:handle/core/vault_files.dart';
import 'package:handle/home.dart';
import 'package:handle/strings.dart';
import 'package:handle/todo_row.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_files.dart';

const month = 'events/2026-12.md';

void main() {
  late FakeFiles files;
  late Directory tmp;
  final opened = <String>[];

  /// Writes wait for this, like slow storage.
  Completer<void>? hold;
  final now = DateTime(2026, 12, 30, 12);

  setUp(() {
    files = FakeFiles();
    tmp = Directory.systemTemp.createTempSync('handle-test');
    opened.clear();
    hold = null;
    // Stands in for MainActivity.kt. home_test.dart covers its failures.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('handle/vault'), (
          call,
        ) async {
          final args = call.arguments as Map?;
          final path = args?['path'] as String?;
          try {
            switch (call.method) {
              case 'folder':
                return ['Vault', 'Vault'];
              case 'backupDir':
                return tmp.path;
              case 'list':
                final l = await files.list();
                return [
                  [for (final s in l) s.path],
                  [for (final s in l) s.modified],
                  [for (final s in l) s.size],
                ];
              case 'allFiles':
                return true;
              case 'read' || 'peek':
                return await files.read(path!);
              case 'create':
                await files.create(path!);
              case 'open':
                opened.add(path!);
              case 'write':
                await hold?.future;
                await files.write(
                  path!,
                  args!['bytes'] as Uint8List,
                  expected: args['expected'] as Uint8List,
                );
            }
            return null;
          } on NoteChanged {
            throw PlatformException(code: 'changed');
          } on NoteMissing {
            throw PlatformException(code: 'missing');
          }
        });
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// Lets real file work and the screen catch up.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 40; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await t.pump(const Duration(milliseconds: 30));
    }
  }

  Future<void> tap(WidgetTester t, Object what) async {
    await t.tap(what is String ? find.text(what) : what as Finder);
    await settle(t);
  }

  Future<void> start(WidgetTester t, {bool calendar = true}) async {
    t.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Home(now: () => now)));
    await settle(t);
    if (calendar) await tap(t, S.calendar);
  }

  Future<void> report(WidgetTester t, String? path) async {
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'handle/vault',
      const StandardMethodCodec().encodeMethodCall(MethodCall('changed', path)),
      (_) {},
    );
    await t.pump(const Duration(milliseconds: 200));
    await settle(t);
  }

  /// The day an event's tile starts on, from the 28th in the last week shown.
  double left(WidgetTester t, String title) =>
      t.getTopLeft(find.textContaining(title)).dx;

  testWidgets('events show in month, week and day, and todos never', (t) async {
    files.put(
      'any/노트.md',
      '- 회의 [event:: 2026-12-30] [time:: 09:00-10:00]\n'
          '- Off [event:: 2026-12-28]\n'
          '- [ ] todo [event:: 2026-12-30] 📅 2026-12-30\n'
          '- Later [event:: 2027-02-03]\n',
    );
    await start(t);
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('회의'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    expect(left(t, 'Off'), lessThan(left(t, '회의')));
    expect(find.text('todo'), findsNothing);
    expect(find.text('Later'), findsNothing);
    await tap(t, 'Week');
    expect(find.text('회의'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('todo'), findsNothing);
    await tap(t, 'Day');
    expect(find.textContaining('회의'), findsOneWidget);
    expect(find.textContaining('09:00–10:00'), findsOneWidget);
    expect(find.text('Off'), findsNothing);
    expect(find.text('todo'), findsNothing);
  });

  testWidgets('an event over several days is one bar', (t) async {
    files.put(
      'a.md',
      '- Trip [event:: 2026-12-29] [end:: 2027-01-05]\n'
          '- One [event:: 2026-12-22]\n',
    );
    await start(t);
    Size bar(String s) => t.getSize(
      find.ancestor(of: find.text(s), matching: find.byType(Container)).first,
    );
    // The last week shown: from Tuesday to Sunday.
    expect(find.text('Trip'), findsOneWidget);
    expect(bar('Trip').width, greaterThan(bar('One').width * 5.5));
    await tap(t, 'Week');
    expect(find.text('Trip'), findsOneWidget);
  });

  testWidgets('Back closes the list of a day, then returns to the month', (
    t,
  ) async {
    files.put(
      'a.md',
      [for (var i = 0; i < 9; i++) '- E$i [event:: 2026-12-30]\n'].join(),
    );
    await start(t);
    Future<void> back() async {
      await t.binding.handlePopRoute();
      await settle(t);
    }

    expect(find.text('E8'), findsNothing);
    await tap(t, find.textContaining(RegExp(r'^\+\d$')));
    expect(find.text('E8'), findsOneWidget);
    await back();
    expect(find.text('E8'), findsNothing);
    await tap(t, find.textContaining(RegExp(r'^\+\d$')));
    await tap(t, 'E8');
    expect(find.text('Wed 2026-12-30 · ${S.allDay}'), findsOneWidget);
    await back();
    await back();
    await tap(t, '16');
    expect(find.text('Wed 2026-12-16'), findsOneWidget);
    await back();
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('E0'), findsOneWidget);
  });

  testWidgets('a change by another app shows at once', (t) async {
    files.put('a.md', '- Old [event:: 2026-12-30]\n');
    await start(t);
    files.put('a.md', '- New [event:: 2026-12-30]\n');
    await report(t, 'a.md');
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Old'), findsNothing);
  });

  testWidgets('touching the calendar never writes', (t) async {
    files.put('a.md', '- A [event:: 2026-12-30] [time:: 09:00-10:00]\n');
    await start(t);
    for (final mode in ['Month', 'Week', 'Day']) {
      await tap(t, mode);
      final tile = t.getCenter(find.textContaining('A').first);
      final g = await t.startGesture(tile);
      await t.pump(const Duration(seconds: 1));
      await g.moveBy(const Offset(20, 60));
      await t.pump();
      await g.moveBy(const Offset(20, 60));
      await g.up();
      await settle(t);
      t
          .state<NavigatorState>(find.byType(Navigator).first)
          .popUntil((route) => route.isFirst);
      await settle(t);
      expect(find.byTooltip(S.newEvent), findsOneWidget);
    }
    expect(files.writes, 0);
    expect(files.creates, 0);
  });

  testWidgets('a new event goes to its month, once', (t) async {
    await start(t);
    await tap(t, find.byTooltip(S.newEvent));
    // Today, at the next full hour.
    expect(find.text('Wed 2026-12-30'), findsNWidgets(2));
    expect(find.text('13:00'), findsOneWidget);
    expect(find.text('14:00'), findsOneWidget);
    await t.enterText(find.byType(TextField), '회의');
    await t.pump();
    await t.tap(find.text(S.save));
    await t.tap(find.text(S.save), warnIfMissed: false);
    await settle(t);
    expect(
      files.text(month),
      '- 회의 [event:: 2026-12-30] [time:: 13:00-14:00]\n',
    );
    expect(find.text('회의'), findsOneWidget);
    // The next one starts empty. All day, until tomorrow.
    await tap(t, find.byTooltip(S.newEvent));
    await t.enterText(find.byType(TextField), 'Trip');
    await tap(t, S.allDay);
    expect(find.text('13:00'), findsNothing);
    await tap(t, find.text('Wed 2026-12-30').last);
    expect(find.text(S.noDate), findsNothing);
    await tap(t, find.text('31').last);
    await tap(t, S.ok);
    await tap(t, S.save);
    expect(
      files.text(month),
      endsWith('- Trip [event:: 2026-12-30] [end:: 2026-12-31]\n'),
    );
  });

  testWidgets('a half-typed event survives a restart', (t) async {
    await start(t);
    await tap(t, find.byTooltip(S.newEvent));
    await t.enterText(find.byType(TextField), 'half');
    await t.pumpWidget(const SizedBox());
    await start(t);
    await tap(t, find.byTooltip(S.newEvent));
    expect(find.text('half'), findsOneWidget);
    expect(files.writes, 0);
  });

  testWidgets('an event that ends before it starts cannot be saved', (t) async {
    files.put('a.md', '- A [event:: 2026-12-30]\n');
    await start(t);
    await tap(t, 'A');
    await tap(t, find.byTooltip(S.editEvent));
    await tap(t, find.text('Wed 2026-12-30').last);
    await tap(t, find.text('1').last);
    await tap(t, S.ok);
    expect(find.text(S.endsBeforeStart), findsOneWidget);
    expect(
      t.widget<FilledButton>(find.widgetWithText(FilledButton, S.save)).enabled,
      isFalse,
    );
  });

  testWidgets('an edit changes the line where it is', (t) async {
    files.put('a.md', 'x\n- A [event:: 2026-12-30] ^id\n- [ ] t');
    await start(t);
    await tap(t, 'A');
    expect(find.text('Wed 2026-12-30 · ${S.allDay}'), findsOneWidget);
    await tap(t, 'a.md');
    expect(opened, ['a.md']);
    await tap(t, find.byTooltip(S.editEvent));
    await t.enterText(find.byType(TextField), 'B');
    await tap(t, S.save);
    expect(files.text('a.md'), 'x\n- B [event:: 2026-12-30] ^id\n- [ ] t');
    // Still on the event, which has its new title.
    expect(find.text('B'), findsOneWidget);
    expect(find.text(S.eventGone), findsNothing);
    files.put('a.md', '- C [event:: 2026-12-30]\n');
    await report(t, 'a.md');
    expect(find.text(S.eventGone), findsOneWidget);
  });

  testWidgets('an edit that is refused keeps the form and says why', (t) async {
    files.put('a.md', '- A [event:: 2026-12-30]\n');
    await start(t);
    await tap(t, 'A');
    await tap(t, find.byTooltip(S.editEvent));
    await t.enterText(find.byType(TextField), 'B');
    files.put('a.md', '- A! [event:: 2026-12-30]\n');
    await tap(t, S.save);
    expect(find.textContaining('Not saved'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    expect(files.text('a.md'), '- A! [event:: 2026-12-30]\n');
  });

  testWidgets('delete asks first', (t) async {
    files.put('a.md', '- A [event:: 2026-12-30]\n- [ ] t\n');
    await start(t);
    await tap(t, 'A');
    await tap(t, find.byTooltip(S.deleteEvent));
    expect(find.text(S.deleteTitle), findsOneWidget);
    await tap(t, S.cancel);
    expect(files.writes, 0);
    await tap(t, find.byTooltip(S.deleteEvent));
    await tap(t, S.delete);
    expect(files.text('a.md'), '- [ ] t\n');
    expect(find.text('A'), findsNothing);
    expect(find.text('December 2026'), findsOneWidget);
  });

  testWidgets('Back while a delete is saving leaves the calendar', (t) async {
    files.put('a.md', '- A [event:: 2026-12-30]\n');
    await start(t);
    await tap(t, 'A');
    await tap(t, find.byTooltip(S.deleteEvent));
    hold = Completer();
    await tap(t, S.delete);
    expect(files.writes, 0);
    await t.binding.handlePopRoute();
    await settle(t);
    hold!.complete();
    await settle(t);
    expect(files.text('a.md'), '');
    expect(find.byTooltip(S.newEvent), findsOneWidget);
    expect(find.text('December 2026'), findsOneWidget);
  });

  testWidgets('a long press moves a half-typed event there', (t) async {
    await start(t);
    await tap(t, find.byTooltip(S.newEvent));
    await t.enterText(find.byType(TextField), 'half');
    await t.binding.handlePopRoute();
    await settle(t);
    await t.longPressAt(t.getCenter(find.text('16')) + const Offset(0, 60));
    await settle(t);
    expect(find.text('half'), findsOneWidget);
    expect(find.text('Wed 2026-12-16'), findsNWidgets(2));
  });

  testWidgets('an event lists its todos from any note, and ticks them', (
    t,
  ) async {
    files
      ..put(
        'a.md',
        '- [[ALM 1]] [event:: 2026-12-30]\n- [[Fair]] [event:: 2027-06-01]\n',
      )
      ..put('x/b.md', '- [ ] slides [[work/ALM 1|it]] [[Fair]]\n- [ ] other\n')
      ..put('c.md', '- [x] room [[alm 1]]\n');
    await start(t);
    await tap(t, 'ALM 1');
    expect(find.textContaining('slides'), findsOneWidget);
    expect(find.textContaining('room'), findsOneWidget);
    expect(find.textContaining('other'), findsNothing);
    // The panel offers its other event, not the one already open.
    await tap(t, find.byType(TodoRow).first);
    expect(find.text('slides'), findsNWidgets(2));
    expect(find.text(S.changeEvent), findsNWidgets(2));
    expect(find.byTooltip(S.openEvent), findsOneWidget);
    expect(find.text('Fair'), findsOneWidget);
    await tap(t, find.byType(ModalBarrier).last);
    await tap(t, find.byType(Checkbox).first);
    expect(files.text('x/b.md'), startsWith('- [x] slides'));
    expect(files.notes.keys, ['a.md', 'x/b.md', 'c.md']);
  });

  testWidgets('the first todo names its event, avoiding taken names', (
    t,
  ) async {
    files.put(
      'a.md',
      '- ALM [event:: 2026-12-30]\n- [[alm]] [event:: 2026-12-01]\n',
    );
    await start(t);
    await tap(t, 'ALM');
    await tap(t, S.newTodo);
    expect(find.text('ALM 12-30'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'alm');
    await t.pump();
    expect(find.text(S.nameTaken('alm 12-30')), findsOneWidget);
    await tap(t, S.useName('alm 12-30'));
    await tap(t, S.save);
    expect(
      files.text('a.md'),
      '- [[alm 12-30]] [event:: 2026-12-30]\n- [[alm]] [event:: 2026-12-01]\n',
    );
    await t.enterText(find.byType(TextField), 'slides');
    await t.pump();
    await tap(t, S.add);
    expect(files.text(Vault.todoFile), '- [ ] slides [[alm 12-30]]\n');
    expect(find.textContaining('slides'), findsOneWidget);
    expect(find.text(S.eventGone), findsNothing);
  });

  testWidgets('a new event with a taken name suggests adding the date', (
    t,
  ) async {
    files.put('a.md', '- [[ALM]] [event:: 2026-12-01]\n');
    await start(t);
    await tap(t, find.byTooltip(S.newEvent));
    await t.enterText(find.byType(TextField), '[[alm]]');
    await t.pump();
    await tap(t, S.save);
    expect(files.creates, 0);
    expect(find.text(S.nameTaken('alm 12-30')), findsOneWidget);
    await tap(t, S.useName('alm 12-30'));
    await tap(t, S.save);
    expect(
      files.text(month),
      startsWith('- [[alm 12-30]] [event:: 2026-12-30]'),
    );
  });

  testWidgets('a todo shows its event, and one can be picked', (t) async {
    files
      ..put(
        'a.md',
        '- [[ALM 1]] [event:: 2026-12-31]\n- Past [event:: 2020-01-01]\n',
      )
      ..put('b.md', '- [ ] slides [[ALM 1]]\n');
    await start(t, calendar: false);
    expect(find.textContaining('ALM 1 · b.md'), findsOneWidget);
    await tap(t, 'slides');
    await tap(t, find.byTooltip(S.openEvent));
    expect(find.text('Thu 2026-12-31 · ${S.allDay}'), findsOneWidget);
    await tap(t, find.byType(BackButton));
    await tap(t, find.byTooltip(S.newTodo));
    await t.enterText(find.byType(TextField), 'room');
    await tap(t, S.noEvent);
    expect(find.text('Past'), findsNothing);
    await tap(t, find.text('ALM 1').last);
    await tap(t, S.add);
    expect(files.text(Vault.todoFile), '- [ ] room [[ALM 1]]\n');
  });

  testWidgets('an open todo can be linked, moved to another event and freed', (
    t,
  ) async {
    files
      ..put(
        'a.md',
        '- [[ALM]] [event:: 2026-12-31]\n- Fair [event:: 2027-01-02]\n',
      )
      ..put('b.md', '- [ ] slides 📅 2026-12-31\n- [x] old [[ALM]]\n');
    await start(t, calendar: false);
    Future<void> pick(String row, String event) async {
      await tap(t, 'slides');
      await tap(t, row);
      await tap(t, find.text(event).last);
    }

    String line() => files.text('b.md').split('\n').first;
    await pick(S.linkEvent, S.noEvent);
    expect(files.writes, 0);
    await pick(S.linkEvent, 'ALM');
    expect(line(), '- [ ] slides [[ALM]] 📅 2026-12-31');
    expect(find.text('slides'), findsOneWidget);
    expect(find.textContaining('ALM · b.md'), findsOneWidget);
    // This event has no name yet.
    await pick(S.changeEvent, 'Fair');
    await tap(t, S.save);
    // The event is saved first, then the todo.
    await settle(t);
    expect(files.text('a.md'), contains('- [[Fair]] [event:: 2027-01-02]'));
    expect(line(), '- [ ] slides [[Fair]] 📅 2026-12-31');
    await pick(S.changeEvent, S.noEvent);
    expect(line(), '- [ ] slides 📅 2026-12-31');
    await tap(t, 'slides');
    expect(find.text(S.linkEvent), findsOneWidget);
    expect(files.text('b.md'), endsWith('\n- [x] old [[ALM]]\n'));
  });

  test('an event spans its days without its end', () {
    DateTime d(int y, int m, int day, [int h = 0, int min = 0]) =>
        DateTime(y, m, day, h, min);
    for (final (time, start, end) in [
      (
        (date: '2026-12-31', until: null, start: null, end: null),
        d(2026, 12, 31),
        d(2027, 1, 1),
      ),
      (
        (date: '2026-12-30', until: '2027-01-02', start: null, end: null),
        d(2026, 12, 30),
        d(2027, 1, 3),
      ),
      (
        (date: '2026-12-31', until: '2027-01-01', start: 1320, end: 60),
        d(2026, 12, 31, 22),
        d(2027, 1, 1, 1),
      ),
      (
        (date: '2026-12-31', until: null, start: 1320, end: 1440),
        d(2026, 12, 31, 22),
        d(2027, 1, 1),
      ),
      (
        (date: '2026-12-31', until: null, start: 1439, end: null),
        d(2026, 12, 31, 23, 59),
        d(2027, 1, 1),
      ),
      (
        (date: '2026-12-30', until: '2026-12-31', start: 600, end: null),
        d(2026, 12, 30, 10),
        d(2027, 1, 1),
      ),
    ]) {
      expect(spanOf(time), (start, end), reason: '$time');
    }
  });
}
