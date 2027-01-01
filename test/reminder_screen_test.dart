import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handle/core/vault_files.dart';
import 'package:handle/home.dart';
import 'package:handle/strings.dart';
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

  // Stands in for Reminders.kt.
  var version = 0, clashes = 0, canShow = true;
  List<Object?> shown = [], plan = [];
  final notified = <Map<Object?, Object?>>[];
  String? tappedKey;

  setUp(() {
    version = clashes = 0;
    canShow = true;
    shown = [];
    plan = [];
    notified.clear();
    tappedKey = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('handle/reminders'), (
          call,
        ) async {
          switch (call.method) {
            case 'state':
              return [version, shown, plan, canShow];
            case 'save':
              final args = call.arguments as Map;
              if (clashes > 0) {
                clashes--;
                version++;
              }
              if (args['version'] != version) return false;
              version++;
              shown = args['shown'] as List;
              plan = args['plan'] as List;
              notified.addAll((args['show'] as List).cast());
              return true;
            case 'tapped':
              final was = tappedKey;
              tappedKey = null;
              return was;
          }
          return null;
        });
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
              if (args['first'] == false) allowed = canShow = true;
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

  Future<void> resume(WidgetTester t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(t);
  }

  Future<void> tapReminder(WidgetTester t, Object key) async {
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'handle/reminders',
      const StandardMethodCodec().encodeMethodCall(MethodCall('tapped', key)),
      (_) {},
    );
    await settle(t);
  }

  List<String> times() => [for (final k in plan) '$k'.substring(0, 16)];

  testWidgets('the bell sets, changes and removes a reminder on a todo', (
    t,
  ) async {
    files.put('a.md', '- [ ] Call 📅 2026-12-31\n');
    await start(t, calendar: false);
    expect(plan, isEmpty);
    await tap(t, find.byTooltip(S.remindMe));
    await tap(t, 'The day before at 09:00');
    expect(
      files.text('a.md'),
      '- [ ] Call [remind:: 1 day before, 09:00] 📅 2026-12-31\n',
    );
    expect(find.text('Call'), findsOneWidget);
    await tap(t, 'Call');
    expect(find.text('Reminder: The day before at 09:00'), findsOneWidget);
    await tap(t, S.remindMe);
    await tap(t, S.cancel);
    expect(times(), ['2026-12-30 09:00']);
    await tap(t, find.byTooltip(S.remindMe));
    await tap(t, 'On the day at 09:00');
    expect(times(), ['2026-12-31 09:00']);
    await tap(t, find.byTooltip(S.remindMe));
    await tap(t, S.noReminder);
    expect(files.text('a.md'), '- [ ] Call 📅 2026-12-31\n');
    expect(plan, isEmpty);
  });

  testWidgets('a todo without a date gets a date and time of its own', (
    t,
  ) async {
    files.put('a.md', '- [ ] Call\n');
    await start(t, calendar: false);
    await tap(t, find.byTooltip(S.remindMe));
    expect(find.textContaining('On the day'), findsNothing);
    await tap(t, S.otherTime);
    await tap(t, '31');
    await tap(t, S.ok);
    await tap(t, find.byIcon(Icons.keyboard_outlined));
    await t.enterText(find.byType(TextField).first, '18');
    await t.enterText(find.byType(TextField).last, '30');
    await tap(t, 'OK');
    expect(files.text('a.md'), '- [ ] Call [remind:: 2026-12-31 18:30]\n');
    expect(times(), ['2026-12-31 18:30']);
  });

  testWidgets('a time that has passed is refused', (t) async {
    files.put('a.md', '- [ ] Call 📅 2026-12-30\n');
    now = DateTime(2026, 12, 30, 10);
    await start(t, calendar: false);
    await tap(t, find.byTooltip(S.remindMe));
    expect(find.text(S.timeOver), findsNWidgets(2));
    await tap(t, 'On the day at 09:00');
    expect(files.writes, 0);
    await tap(t, S.otherTime);
    await tap(t, S.ok);
    await tap(t, 'OK');
    expect(find.text(S.timeOver), findsOneWidget);
    expect(files.writes, 0);
  });

  testWidgets('an event has its own choices, and a reminder follows it', (
    t,
  ) async {
    files.put(month, '- ALM [event:: 2026-12-30] [time:: 14:00-15:00]\n');
    await start(t);
    await tap(t, find.textContaining('ALM').first);
    await tap(t, S.remindMe);
    await tap(t, '1 hour before');
    expect(
      files.text(month),
      '- ALM [event:: 2026-12-30] [time:: 14:00-15:00] '
      '[remind:: 1 hour before]\n',
    );
    expect(find.text('Reminder: 1 hour before'), findsOneWidget);
    expect(times(), ['2026-12-30 13:00']);
    files.put(
      month,
      files.text(month).replaceFirst('2026-12-30', '2026-12-31'),
    );
    await resume(t);
    expect(times(), ['2026-12-31 13:00']);
  });

  testWidgets('one that cannot come says why', (t) async {
    files.put(
      'a.md',
      '- [ ] a [remind:: 1 day before, 09:00]\n- [ ] b [remind:: soon]\n',
    );
    await start(t, calendar: false);
    expect(find.textContaining(S.reminderProblem), findsNWidgets(2));
    await tap(t, 'a');
    expect(find.textContaining('needs a due date'), findsOneWidget);
    await tap(t, find.byType(ModalBarrier).last);
    await tap(t, 'b');
    expect(find.textContaining('"soon"'), findsOneWidget);
    expect(plan, isEmpty);
  });

  const due =
      '- [[ALM]] [event:: 2026-12-30] [time:: 14:00] [remind:: 1 hour before]\n'
      '- [ ] Slides [[ALM]]\n- [x] Room [[ALM]]\n'
      '- [ ] [[x|Call]] [remind:: 2026-12-30 13:00] 📅 2026-12-31\n';

  testWidgets('what is due is shown once, and a tap opens it', (t) async {
    files.put('a.md', due);
    now = DateTime(2026, 12, 30, 13);
    clashes = 1;
    await start(t, calendar: false);
    expect(
      {for (final n in notified) (n['title'], n['text'])},
      {
        ('ALM <1>', 'Wed 2026-12-30 · 14:00'),
        ('Call', 'Due 2026-12-31'), //
      },
    );
    await resume(t);
    expect(notified, hasLength(2));
    Object key(String title) =>
        notified.firstWhere((n) => n['title'] == title)['key']!;
    await tapReminder(t, key('ALM <1>'));
    expect(find.byTooltip(S.editEvent), findsOneWidget);
    await tapReminder(t, key('Call'));
    expect(find.text(S.todo), findsOneWidget);
    expect(find.byType(Checkbox), findsOneWidget);
    await tap(t, find.byType(Checkbox));
    expect(files.text('a.md'), contains('- [x] [[x|Call]]'));
    expect(find.byType(Checkbox), findsOneWidget);
    // Untick it, then use everything else on the page.
    await tap(t, find.byType(Checkbox));
    await tap(t, S.changeDate);
    expect(find.text(S.currentDate('2026-12-31')), findsOneWidget);
    await tap(t, S.cancel);
    await tap(t, S.remindMe);
    expect(find.text(S.noReminder), findsOneWidget);
    await tap(t, S.cancel);
    expect(find.text(S.openNote), findsOneWidget);
    expect(find.text('a.md'), findsOneWidget);
    // The page follows the todo once it is linked.
    await tap(t, S.linkEvent);
    await tap(t, find.text('ALM').last);
    expect(
      files.text('a.md'),
      contains('- [ ] [[x|Call]] [remind:: 2026-12-30 13:00] [[ALM]] 📅'),
    );
    expect(find.text('Call'), findsOneWidget);
    expect(find.text(S.changeEvent), findsOneWidget);
    expect(find.text(S.reminderGone), findsNothing);
    expect(notified, hasLength(2));
  });

  testWidgets('a tap that starts Handle opens the item after reading', (
    t,
  ) async {
    files.put('a.md', due);
    now = DateTime(2026, 12, 30, 13);
    await start(t, calendar: false);
    tappedKey = notified.first['key']! as String;
    await t.pumpWidget(const SizedBox());
    await start(t, calendar: false);
    expect(find.text(S.todo).evaluate().length, 1);
  });

  testWidgets('a tap on one that is gone says so', (t) async {
    files.put('a.md', due);
    now = DateTime(2026, 12, 30, 13);
    await start(t, calendar: false);
    files.put('a.md', 'x');
    await tapReminder(t, notified.first['key']!);
    expect(find.text(S.reminderGone), findsOneWidget);
  });

  testWidgets('refused notifications are told, and asked for when setting', (
    t,
  ) async {
    canShow = false;
    files.put('a.md', '- [ ] a 📅 2026-12-31\n');
    await start(t, calendar: false);
    expect(find.text(S.remindersNotAllowed), findsNothing);
    files.put('a.md', '- [ ] a [remind:: on the day, 09:00] 📅 2026-12-31\n');
    await resume(t);
    expect(find.text(S.remindersNotAllowed), findsOneWidget);
    asked.clear();
    await tap(t, find.byTooltip(S.remindMe));
    await tap(t, 'The day before at 09:00');
    expect(asked, [false]);
    expect(find.text(S.remindersNotAllowed), findsNothing);
  });

  testWidgets('a failed reading keeps the plan', (t) async {
    files.put('a.md', '- [ ] a [remind:: 2026-12-31 09:00]\n');
    await start(t, calendar: false);
    expect(plan, hasLength(1));
    failing = true;
    files.put('a.md', 'x');
    await resume(t);
    expect(plan, hasLength(1));
  });

  testWidgets('large text fits', (t) async {
    files.put('a.md', due);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await start(t, calendar: false);
    await tap(t, find.byTooltip(S.remindMe).first);
    expect(t.takeException(), isNull);
  });

  testWidgets('while refused they stay due, and come once allowed', (t) async {
    canShow = allowed = false;
    now = DateTime(2026, 12, 30, 13);
    files.put('a.md', due);
    await start(t, calendar: false);
    expect(notified, isEmpty);
    canShow = allowed = true;
    await resume(t);
    expect(notified, hasLength(2));
    await resume(t);
    expect(notified, hasLength(2));
  });

  testWidgets('taps do not pile up pages, and a wrong item never opens', (
    t,
  ) async {
    const at = '[remind:: 2026-12-30 13:00]';
    now = DateTime(2026, 12, 30, 13);
    files.put('a.md', '- [ ] Bbb $at\n- [ ] Ccc $at\n');
    await start(t, calendar: false);
    for (final n in [...notified, ...notified]) {
      await tapReminder(t, n['key']!);
    }
    await t.pageBack();
    await settle(t);
    expect(find.byTooltip(S.newTodo), findsOneWidget);
    files.put('a.md', '- [ ] Bbb [remind:: 2027-01-02 09:00]\n- [ ] Ccc $at\n');
    await tapReminder(
      t,
      notified.firstWhere((n) => n['title'] == 'Bbb')['key']!,
    );
    expect(find.text(S.reminderGone), findsOneWidget);
    expect(find.text(S.todo), findsNothing);
  });

  testWidgets('a tap whose reading fails opens nothing later', (t) async {
    now = DateTime(2026, 12, 30, 13);
    files.put('a.md', due);
    await start(t, calendar: false);
    failing = true;
    await tapReminder(t, notified.first['key']!);
    failing = false;
    await resume(t);
    expect(find.text(S.todo), findsNothing);
    expect(find.byTooltip(S.newTodo), findsOneWidget);
  });

  testWidgets('nothing is planned before the first reading, and a change by '
      'another app counts at once', (t) async {
    plan = ['2027-01-01 09:00|x|0|a.md'];
    slow = Completer();
    files.put('a.md', '- [ ] a\n');
    await start(t, calendar: false);
    expect(plan, hasLength(1));
    slow!.complete();
    await settle(t);
    expect(plan, isEmpty);
    files.put('a.md', '- [ ] a [remind:: 2026-12-31 09:00]\n');
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'handle/vault',
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('changed', 'a.md'),
      ),
      (_) {},
    );
    await settle(t);
    expect(times(), ['2026-12-31 09:00']);
  });
}
