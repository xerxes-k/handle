import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
  var now = DateTime(2026, 12, 30, 7);

  // Stands in for Report.kt.
  var on = true, minutes = 420, allowed = true, restricted = false;
  var tapped = false, noFolder = false, failing = false;

  /// Listing the notes waits for this.
  Completer<void>? slow;
  final asked = <bool>[];

  setUp(() {
    files = FakeFiles();
    tmp = Directory.systemTemp.createTempSync('handle-test');
    opened.clear();
    hold = null;
    now = DateTime(2026, 12, 30, 7);
    (on, minutes, allowed, restricted) = (true, 420, true, false);
    tapped = noFolder = failing = false;
    slow = null;
    asked.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('handle/report'), (
          call,
        ) async {
          final args = call.arguments as Map?;
          switch (call.method) {
            case 'tapped':
              final was = tapped;
              tapped = false;
              return was;
            case 'set':
              on = args!['on'] as bool;
              minutes = args['minutes'] as int;
            case 'ask':
              asked.add(args!['first'] as bool);
              if (args['first'] == false) allowed = true;
          }
          return [on, minutes, allowed, restricted, true];
        });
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
                return noFolder ? null : ['Vault', 'Vault'];
              case 'backupDir':
                return tmp.path;
              case 'list':
                if (failing) throw PlatformException(code: 'failed');
                await slow?.future;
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

  Future<void> tapNotification(WidgetTester t) async {
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'handle/report',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('tapped')),
      (_) {},
    );
    await settle(t);
  }

  const notes =
      '- [[ALM]] [event:: 2026-12-30] [time:: 14:00-15:00]\n'
      '- Jeju trip [event:: 2027-01-02] [end:: 2027-01-04]\n'
      '- [ ] Slides [[ALM]]\n'
      '- [ ] one [[ALM]] 📅 2026-12-30\n- [ ] [[x/y|two]] 📅 2026-12-29\n'
      '- [ ] three 📅 2026-12-28\n- [ ] four 📅 2026-12-27\n'
      '- [ ] five 📅 2026-12-26\n- [ ] six 📅 2026-12-25\n'
      '- [ ] later 📅 2027-01-03\n';

  testWidgets('a tap on the notification starts with the report', (t) async {
    tapped = true;
    files.put('a.md', notes);
    await start(t, calendar: false);
    expect(find.text('Wed 30 Dec'), findsOneWidget);
    for (final text in [
      'Today <6>',
      '14:00 ALM <2>',
      'one',
      'five',
      '+ 1',
      'Thu',
      'Fri',
      'Sat', //
      'Jeju trip, until Mon', 'Sun <1>',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text(S.nothing), findsNWidgets(2));
    expect(find.text('six'), findsNothing);
    expect(find.text('later'), findsNothing);
    expect(find.textContaining('verdue'), findsNothing);
    expect(files.writes, 0);
  });

  testWidgets('lines lead to the day and the event, and ticks count', (
    t,
  ) async {
    files.put('a.md', notes);
    await start(t, calendar: false);
    await tap(t, find.byTooltip(S.report));
    await tap(t, '+ 1');
    expect(find.text('six'), findsOneWidget);
    final rows = t.widgetList<TodoRow>(find.byType(TodoRow)).toList();
    expect(
      [for (final r in rows) r.first],
      [true, for (final _ in rows.skip(1)) false],
    );
    expect(
      [for (final r in rows) r.last],
      [for (final _ in rows.skip(1)) false, true],
    );
    await tap(t, find.byType(Checkbox).first);
    expect(files.text('a.md'), contains('- [x] one'));
    // Still there, to be unticked.
    expect(find.text('one'), findsOneWidget);
    await t.pageBack();
    await settle(t);
    expect(find.text('Today <5>'), findsOneWidget);
    expect(find.text('one'), findsNothing);
    await tap(t, '14:00 ALM <1>');
    expect(find.byTooltip(S.editEvent), findsOneWidget);
    await t.pageBack();
    await settle(t);
    await tap(t, 'Sun <1>');
    expect(find.text('later'), findsOneWidget);
  });

  testWidgets(
    'it follows the notes and the date, and says when nothing is due',
    (t) async {
      await start(t, calendar: false);
      await tapNotification(t);
      expect(find.text(S.nothingToday), findsOneWidget);
      files.put('a.md', '- [ ] new 📅 2026-12-31\n');
      now = DateTime(2026, 12, 31, 7);
      // A second tap, with the report already open.
      await tapNotification(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(t);
      expect(find.text('Thu 31 Dec'), findsOneWidget);
      expect(find.text('new'), findsOneWidget);
      await t.pageBack();
      await settle(t);
      expect(find.byTooltip(S.newTodo), findsOneWidget);
    },
  );

  testWidgets('the time can be changed, and it can be turned off', (t) async {
    await start(t, calendar: false);
    await tap(t, find.byTooltip(S.report));
    await tap(t, find.byTooltip(S.reportSettings));
    expect(find.text('07:00'), findsOneWidget);
    expect(find.text(S.mayMissSamsung), findsOneWidget);
    await tap(t, S.reportTime);
    await tap(t, find.byIcon(Icons.keyboard_outlined));
    await t.enterText(find.byType(TextField).first, '8');
    await t.enterText(find.byType(TextField).last, '30');
    await tap(t, 'OK');
    expect((on, minutes), (true, 510));
    expect(find.text('08:30'), findsOneWidget);
    await tap(t, find.byType(Switch));
    expect((on, minutes), (false, 510));
  });

  testWidgets('it asks once by itself, and says if it was refused', (t) async {
    allowed = false;
    await start(t, calendar: false);
    expect(asked, [true]);
    expect(find.text(S.notAllowed), findsOneWidget);
    await tap(t, find.byTooltip(S.report));
    expect(find.text(S.notAllowed), findsOneWidget);
    await tap(t, S.allowNotifications);
    expect(asked, [true, false]);
    expect(find.text(S.notAllowed), findsNothing);
    allowed = false;
    on = false;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(t);
    expect(find.text(S.notAllowed), findsNothing);
  });

  testWidgets('without a folder a tap shows the welcome, and asks nothing', (
    t,
  ) async {
    noFolder = tapped = true;
    await start(t, calendar: false);
    expect(find.text(S.welcome), findsOneWidget);
    expect(asked, isEmpty);
  });

  testWidgets('large text fits', (t) async {
    files.put('a.md', notes);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await start(t, calendar: false);
    await tap(t, find.byTooltip(S.report));
    expect(t.takeException(), isNull);
    expect(find.text('Today <6>'), findsOneWidget);
  });

  testWidgets('it warns about notes it could not read', (t) async {
    files.put('bad.md', [0x2d, 0xff, 0xfe]);
    await start(t, calendar: false);
    await tapNotification(t);
    expect(find.textContaining('bad.md'), findsOneWidget);
  });

  testWidgets('a failed first reading says so, and can be tried again', (
    t,
  ) async {
    tapped = failing = true;
    files.put('a.md', '- [ ] a 📅 2026-12-30\n');
    await start(t, calendar: false);
    expect(find.text(S.reading), findsNothing);
    failing = false;
    await tap(t, find.widgetWithText(FilledButton, S.refresh));
    expect(find.text('a'), findsOneWidget);
  });

  testWidgets('a failed later reading says it may be out of date', (t) async {
    await start(t, calendar: false);
    failing = true;
    await tap(t, find.byTooltip(S.refresh));
    expect(find.text(S.oldList), findsOneWidget);
    await tapNotification(t);
    expect(find.text(S.oldList), findsOneWidget);
  });

  testWidgets('taps start over instead of piling up', (t) async {
    files.put('a.md', notes);
    await start(t, calendar: false);
    for (var i = 0; i < 3; i++) {
      await tapNotification(t);
      expect(find.text('Wed 30 Dec'), findsOneWidget);
      await tap(t, 'Sun <1>');
    }
    await t.pageBack();
    await settle(t);
    await t.pageBack();
    await settle(t);
    expect(find.byTooltip(S.newTodo), findsOneWidget);
  });

  testWidgets('it shows that notes are being read, and the newest change', (
    t,
  ) async {
    files.put('a.md', 'x');
    await start(t, calendar: false);
    await tapNotification(t);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.textContaining('Newest change'), findsOneWidget);
    slow = Completer();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    slow!.complete();
    await settle(t);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });
}
