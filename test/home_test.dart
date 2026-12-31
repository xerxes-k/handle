import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handle/core/vault.dart';
import 'package:handle/core/vault_files.dart';
import 'package:handle/home.dart';
import 'package:handle/strings.dart';
import 'package:handle/todo_row.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_files.dart';

void main() {
  late FakeFiles files;
  late Directory tmp;
  String? saved;
  String? picks;
  final opened = <String>[];
  bool? allFiles = true;
  var settings = 0;

  /// Make a listing or the folder picker wait.
  Completer<void>? heldList, heldPick;
  var now = DateTime(2026, 12, 30, 12);

  setUp(() {
    files = FakeFiles();
    tmp = Directory.systemTemp.createTempSync('handle-test');
    saved = 'Vault';
    picks = null;
    opened.clear();
    allFiles = true;
    settings = 0;
    now = DateTime(2026, 12, 30, 12);
    // Stands in for MainActivity.kt.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('handle/vault'), (
          call,
        ) async {
          final args = call.arguments as Map?;
          try {
            switch (call.method) {
              case 'folder':
                return saved == null ? null : [saved, saved];
              case 'pick':
                await heldPick?.future;
                if (picks == 'cloud') {
                  throw PlatformException(code: 'notOnDevice');
                }
                saved = picks;
                return picks == null ? null : [picks, picks];
              case 'backupDir':
                return tmp.path;
              case 'list':
                // Only the first listing waits, and its folder is then gone.
                if (heldList case final held?) {
                  heldList = null;
                  await held.future;
                  throw const VaultLost();
                }
                final l = await files.list();
                return [
                  [for (final s in l) s.path],
                  [for (final s in l) s.modified],
                  [for (final s in l) s.size],
                ];
              case 'allFiles':
                return allFiles;
              case 'allowAllFiles':
                settings++;
                return null;
              case 'read' || 'peek':
                return await files.read(args!['path'] as String);
              case 'create':
                await files.create(args!['path'] as String);
                return null;
              case 'open':
                if (args!['path'] == 'none.md') {
                  throw PlatformException(code: 'noObsidian');
                }
                opened.add(args['path'] as String);
                return null;
              case 'write':
                await files.write(
                  args!['path'] as String,
                  args['bytes'] as Uint8List,
                  expected: args['expected'] as Uint8List,
                );
                return null;
            }
          } on VaultLost {
            throw PlatformException(code: 'lost');
          } on NoteChanged {
            throw PlatformException(code: 'changed');
          } on NoteMissing {
            throw PlatformException(code: 'missing');
          }
          throw MissingPluginException();
        });
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// Lets real file work and the screen catch up.
  Future<void> settle(WidgetTester t) async {
    // Each step of saving a file needs a turn of its own.
    for (var i = 0; i < 80; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await t.pump(const Duration(milliseconds: 15));
    }
  }

  Future<void> start(WidgetTester t) async {
    t.view.physicalSize = const Size(2400, 2400); // 800 by 800
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Home(now: () => now)));
    await settle(t);
  }

  /// Opens the panel of the todo called [title].
  Future<void> panel(WidgetTester t, String title) async {
    await t.tap(find.text(title));
    await settle(t);
  }

  testWidgets('first run asks for a folder, then lists open todos', (t) async {
    saved = null;
    files.put('폴더/a.md', '- [ ] 회의 📅 2026-12-29\n- [x] done');
    await start(t);
    expect(find.text(S.welcome), findsOneWidget);
    picks = 'cloud';
    await t.tap(find.text(S.pickFolder));
    await settle(t);
    expect(find.text(S.notOnDevice), findsOneWidget);
    picks = 'Vault';
    await t.tap(find.text(S.pickFolder));
    await settle(t);
    expect(find.text('회의'), findsOneWidget);
    expect(find.textContaining('Overdue, 29 Dec · a.md'), findsOneWidget);
    expect(find.text('done'), findsNothing);
    expect(find.textContaining('1 notes · 1 open todos'), findsOneWidget);
  });

  testWidgets('a ticked todo stays visible and can be unticked', (t) async {
    files.put('a.md', '- [ ] a');
    await start(t);
    await t.tap(find.byType(Checkbox));
    await settle(t);
    expect(files.text('a.md'), startsWith('- [x] a ✅ '));
    await t.tap(find.byTooltip(S.refresh));
    await settle(t);
    expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    await t.tap(find.byType(Checkbox));
    await settle(t);
    expect(files.text('a.md'), '- [ ] a');
  });

  /// Another app's change, as MainActivity.kt reports it.
  Future<void> report(WidgetTester t, String? path) async {
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'handle/vault',
      const StandardMethodCodec().encodeMethodCall(MethodCall('changed', path)),
      (_) {},
    );
    await t.pump(const Duration(milliseconds: 200));
    await settle(t);
  }

  testWidgets('a change by another app shows at once, reading only that note', (
    t,
  ) async {
    files
      ..put('a.md', '- [ ] a')
      ..put('b.md', '- [ ] b');
    await start(t);
    files.reads.clear();
    files.put('a.md', '- [ ] new');
    await report(t, 'a.md');
    expect(find.text('new'), findsOneWidget);
    expect(find.text('a'), findsNothing);
    expect(files.reads, ['a.md']);
    files.notes.remove('a.md');
    await report(t, 'a.md');
    expect(find.text('new'), findsNothing);
    expect(find.text('b'), findsOneWidget);
  });

  testWidgets('a report without a name reads the whole vault again', (t) async {
    files.put('a.md', '- [ ] a');
    await start(t);
    files.put('new/b.md', '- [ ] b');
    await report(t, null);
    expect(find.text('b'), findsOneWidget);
  });

  testWidgets('a changed note that cannot be read is reported', (t) async {
    files.put('a.md', '- [ ] a');
    await start(t);
    files.put('a.md', [0xff, 0xfe]);
    await report(t, 'a.md');
    expect(find.textContaining("Couldn't read 1 note"), findsOneWidget);
  });

  testWidgets('the count and the warning follow reported changes', (t) async {
    files.put('a.md', [0xff]);
    await start(t);
    expect(find.textContaining("Couldn't read 1 note"), findsOneWidget);
    files.put('a.md', '- [ ] mended');
    await report(t, 'a.md');
    expect(find.text('mended'), findsOneWidget);
    expect(find.textContaining("Couldn't read"), findsNothing);
    files.put('b.md', '- [ ] b');
    await report(t, 'b.md');
    expect(find.textContaining('2 notes'), findsOneWidget);
  });

  testWidgets('a report from a lost folder asks for it again', (t) async {
    files.put('a.md', '- [ ] a');
    await start(t);
    files.lost = true;
    await report(t, 'a.md');
    expect(find.text(S.lost), findsOneWidget);
  });

  testWidgets('add on a mended note leaves no stale warning', (t) async {
    files.put('_todo_fromhandle.md', [0xff]);
    await start(t);
    expect(find.textContaining("Couldn't read 1 note"), findsOneWidget);
    files.put('_todo_fromhandle.md', '');
    allFiles = false; // so nothing is reported
    await t.tap(find.byTooltip(S.newTodo));
    await settle(t);
    await t.enterText(find.byType(TextField), 'fresh');
    await t.pump();
    await t.tap(find.text(S.add));
    await settle(t);
    expect(files.text('_todo_fromhandle.md'), contains('fresh'));
    expect(find.textContaining("Couldn't read"), findsNothing);
    expect(find.textContaining('1 notes'), findsOneWidget);
  });

  testWidgets('an old folder found lost does not close the new one', (t) async {
    files.put('a.md', '- [ ] a');
    await start(t);
    final list = heldList = Completer<void>();
    heldPick = Completer<void>();
    addTearDown(() => heldList = heldPick = null);
    picks = 'Other';
    await t.tap(find.byTooltip(S.changeFolder));
    await t.pump();
    // A report for the old folder starts a listing of it while the picker is open.
    await report(t, null);
    heldPick!.complete();
    await settle(t);
    expect(find.text('a'), findsOneWidget);
    // Its permission was released meanwhile, so the old listing fails.
    list.complete();
    await settle(t);
    expect(find.text(S.lost), findsNothing);
  });

  testWidgets('offers the faster access only while it is off', (t) async {
    files.put('a.md', '- [ ] a');
    allFiles = false;
    await start(t);
    await t.tap(find.text(S.allow));
    await settle(t);
    expect(settings, 1);
    for (final other in [true, null]) {
      allFiles = other;
      await t.tap(find.byTooltip(S.refresh));
      await settle(t);
      expect(find.text(S.slow), findsNothing);
    }
  });

  testWidgets('a double tap ticks once', (t) async {
    files.put('a.md', '- [ ] a');
    await start(t);
    await t.tap(find.byType(Checkbox));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byType(Checkbox));
    await settle(t);
    expect(files.writes, 1);
    expect(files.text('a.md'), startsWith('- [x]'));
  });

  testWidgets('says why nothing was saved, and refreshes', (t) async {
    files.put('a.md', '- [ ] old');
    await start(t);
    files.put('a.md', '- [ ] new');
    await t.tap(find.byType(Checkbox));
    await settle(t);
    expect(find.textContaining('Not saved'), findsOneWidget);
    expect(find.text('new'), findsOneWidget);
    expect(files.writes, 0);
  });

  testWidgets('a lost folder can be picked again', (t) async {
    files.put('a.md', '- [ ] a');
    await start(t);
    files.lost = true;
    await t.tap(find.byTooltip(S.refresh));
    await settle(t);
    expect(find.text(S.lost), findsOneWidget);
    files.lost = false;
    picks = 'Vault 2';
    await t.tap(find.text(S.pickFolder));
    await settle(t);
    expect(find.text('a'), findsOneWidget);
    expect(find.text('Vault 2'), findsOneWidget);
  });

  testWidgets('names notes it could not read', (t) async {
    files.put('bad.md', [0xFF]);
    await start(t);
    expect(find.textContaining("Couldn't read 1 note."), findsOneWidget);
    expect(find.textContaining('bad.md'), findsOneWidget);
  });

  testWidgets('the folder cannot be changed during a scan or a tick', (
    t,
  ) async {
    files.put('a.md', '- [ ] a');
    await start(t);
    IconButton button() => t.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.folder_open),
        matching: find.byType(IconButton),
      ),
    );
    expect(button().onPressed, isNotNull);
    await t.tap(find.byType(Checkbox));
    await t.pump();
    expect(button().onPressed, isNull);
    await settle(t);
    await t.tap(find.byTooltip(S.refresh));
    await t.pump();
    expect(button().onPressed, isNull);
    await settle(t);
    expect(button().onPressed, isNotNull);
  });

  /// The headings and todo texts, from top to bottom.
  List<String> order(WidgetTester t, List<String> texts) {
    final at = {
      for (final x in texts)
        if (find.text(x).evaluate().isNotEmpty)
          x: t.getTopLeft(find.text(x)).dy,
    };
    return at.keys.toList()..sort((a, b) => at[a]!.compareTo(at[b]!));
  }

  testWidgets('sections, and they change at midnight', (t) async {
    files.put(
      'a.md',
      '- [ ] in\n- [ ] up 📅 2026-12-31\n- [ ] now 📅 2026-12-30\n'
          '- [ ] late 📅 2026-12-29\n',
    );
    now = DateTime(2026, 12, 30, 23, 59, 58);
    await start(t);
    final all = [
      'Overdue · 1', 'late', 'Today · 1', 'now', //
      'Upcoming · 1', 'up', 'Inbox · 1', 'in',
    ];
    expect(order(t, all), all);
    await t.tap(find.text('Overdue · 1'));
    await t.pump();
    expect(find.text('late'), findsNothing);
    expect(find.text('now'), findsOneWidget);
    await t.tap(find.text('Overdue · 1'));
    await t.pump();
    now = DateTime(2026, 12, 31, 0, 0, 1);
    await t.pump(const Duration(seconds: 4));
    await t.pump();
    final next = ['Overdue · 2', 'late', 'now', 'Today · 1', 'up', 'in'];
    expect(order(t, next), next);
    expect(find.textContaining('Upcoming'), findsNothing);
  });

  testWidgets('returning to the app shows edits made elsewhere', (t) async {
    files.put('a.md', '- [ ] a 📅 2026-12-30');
    await start(t);
    files.put('a.md', '- [ ] b 📅 2026-12-30');
    now = DateTime(2027, 1, 2);
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await settle(t);
    expect(find.text('b'), findsOneWidget);
    expect(find.text('Overdue · 1'), findsOneWidget);
  });

  group('dates', () {
    testWidgets('OK picks today, "No date" removes it', (t) async {
      files.put('a.md', '- [ ] a ^x\n');
      await start(t);
      await panel(t, 'a');
      await t.tap(find.text(S.changeDate));
      await settle(t);
      expect(find.text('Wednesday, December 30, 2026'), findsOneWidget);
      await t.tap(find.text(S.ok));
      await settle(t);
      expect(files.text('a.md'), '- [ ] a 📅 2026-12-30 ^x\n');
      expect(find.text('Today · 1'), findsOneWidget);
      await panel(t, 'a');
      expect(find.text('Due 2026-12-30'), findsOneWidget);
      await t.tap(find.text(S.changeDate));
      await settle(t);
      expect(find.text(S.currentDate('2026-12-30')), findsOneWidget);
      await t.tap(find.text(S.noDate));
      await settle(t);
      expect(files.text('a.md'), '- [ ] a ^x\n');
      expect(find.text('Inbox · 1'), findsOneWidget);
    });

    testWidgets('opens on today even if the todo is due later', (t) async {
      files.put('a.md', '- [ ] a 📅 2028-02-29\n');
      await start(t);
      await panel(t, 'a');
      await t.tap(find.text(S.changeDate));
      await settle(t);
      expect(find.text('Wednesday, December 30, 2026'), findsOneWidget);
      await t.tap(find.text(S.cancel));
      await settle(t);
      expect(files.writes, 0);
    });

    testWidgets('the month shows 12 months and the year shows years', (
      t,
    ) async {
      files.put('a.md', '- [ ] a\n');
      await start(t);
      await panel(t, 'a');
      await t.tap(find.text(S.changeDate));
      await settle(t);
      // Weeks start on Monday: the 28th is one, below the first heading.
      expect(
        t.getCenter(find.text('28')).dx,
        lessThan(t.getCenter(find.text('29')).dx),
      );
      expect(
        t.getCenter(find.text('27')).dx,
        greaterThan(t.getCenter(find.text('26')).dx),
      );
      expect(
        t.getCenter(find.text('28')).dy,
        greaterThan(t.getCenter(find.text('27')).dy),
      );
      await t.tap(find.text('December'));
      await settle(t);
      for (final m in ['Jan', 'Feb', 'Jun', 'Nov', 'Dec']) {
        expect(find.text(m), findsOneWidget);
      }
      await t.tap(find.text('Feb'));
      await settle(t);
      await t.tap(find.text('2026'));
      await settle(t);
      await t.tap(find.text('2028'));
      await settle(t);
      await t.tap(find.text('29'));
      await settle(t);
      expect(find.text('Tuesday, February 29, 2028'), findsOneWidget);
      await t.tap(find.text(S.ok));
      await settle(t);
      expect(files.text('a.md'), '- [ ] a 📅 2028-02-29\n');
    });
  });

  group('adding', () {
    Future<void> type(WidgetTester t, String text) async {
      await t.tap(find.byTooltip(S.newTodo));
      await settle(t);
      await t.enterText(find.byType(TextField), text);
      await t.pump();
    }

    testWidgets('a todo, once, even with a double tap', (t) async {
      files.put('a.md', 'x');
      await start(t);
      await type(t, '우유 사기');
      await t.tap(find.text(S.add));
      await t.tap(find.text(S.add), warnIfMissed: false);
      await settle(t);
      expect(files.text(Vault.todoFile), '- [ ] 우유 사기\n');
      expect(find.byType(TextField), findsNothing);
      expect(find.text('우유 사기'), findsOneWidget);
      // The next one starts empty.
      await type(t, 'b');
      await t.tap(find.text(S.noDate).last);
      await settle(t);
      await t.tap(find.text(S.ok));
      await settle(t);
      await t.tap(find.text(S.add));
      await settle(t);
      expect(
        files.text(Vault.todoFile),
        '- [ ] 우유 사기\n- [ ] b 📅 2026-12-30\n',
      );
    });

    testWidgets('half-typed text survives a restart', (t) async {
      files.put('a.md', 'x');
      await start(t);
      await type(t, 'half');
      await t.pumpWidget(const SizedBox());
      await start(t);
      await t.tap(find.byTooltip(S.newTodo));
      await settle(t);
      expect(find.text('half'), findsOneWidget);
    });

    testWidgets('a failure keeps the text and says why', (t) async {
      files.put(Vault.todoFile, '```\n');
      await start(t);
      await type(t, 'a');
      await t.tap(find.text(S.add));
      await settle(t);
      expect(find.textContaining('Not saved'), findsOneWidget);
      expect(find.text('a'), findsOneWidget);
      expect(files.text(Vault.todoFile), '```\n');
    });
  });

  testWidgets('a note opens from the panel, and nothing changes', (t) async {
    files.put('폴더/내 노트.md', '- [ ] a');
    files.put('none.md', '- [ ] b');
    await start(t);
    await panel(t, 'a');
    await t.tap(find.text('폴더/내 노트.md'));
    await settle(t);
    expect(opened, ['폴더/내 노트.md']);
    await panel(t, 'b');
    // The second tap mustn't close what is below the panel.
    await t.tap(find.text(S.openNote));
    await t.tap(find.text(S.openNote), warnIfMissed: false);
    await settle(t);
    expect(find.text(S.noObsidian), findsOneWidget);
    expect(find.byTooltip(S.newTodo), findsOneWidget);
    expect(files.writes, 0);
  });

  group('rows', () {
    final long = 'A very long todo that goes on and on ' * 5;
    final name = 'a very long note name ' * 8;

    for (final scale in [1.0, 2.0]) {
      testWidgets('are all the same height, at text size $scale', (t) async {
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        files
          ..put('a.md', '- [ ] a')
          ..put('b.md', '- [ ] 회의 준비 🎉 📅 2026-12-29')
          ..put('c.md', '- [ ] $long📅 2026-12-28')
          ..put('$name.md', '- [ ] d [[Trip]] [[Fair]] 📅 2026-12-30')
          ..put('e.md', '- [ ] e 🔁 every day 📅 2026-12-30')
          ..put('f.md', '- [ ] f [remind:: 1 day before, 09:00]')
          ..put('g.md', '- [ ] g')
          ..put(
            'h.md',
            '- [[Trip]] [event:: 2026-12-31]\n- [[Fair]] [event:: 2026-12-31]',
          );
        await start(t);
        t.view.physicalSize = const Size(1080, 7200); // 360 wide
        await settle(t);
        // The last todo is ticked.
        await t.tap(find.byType(Checkbox).last);
        await settle(t);
        expect(t.takeException(), isNull);
        final heights = {
          for (final e in find.byType(TodoRow).evaluate())
            t
                .getSize(
                  find
                      .descendant(
                        of: find.byWidget(e.widget),
                        matching: find.byType(InkWell),
                      )
                      .first,
                )
                .height,
        };
        expect(find.byType(TodoRow), findsNWidgets(7));
        expect(heights, hasLength(1));
        // The test font can't show it, but real fonts differ in height.
        for (final text in t.widgetList<Text>(
          find.descendant(
            of: find.byType(TodoRow),
            matching: find.byType(Text),
          ),
        )) {
          expect(text.strutStyle?.forceStrutHeight, isTrue);
        }
      });
    }

    testWidgets('cut long text, and a tap shows all of it', (t) async {
      files.put('폴더/$name.md', '- [ ] $long');
      await start(t);
      t.view.physicalSize = const Size(1080, 2400);
      await settle(t);
      bool cut(Finder f) => t
          .renderObject<RenderParagraph>(
            find.descendant(of: f, matching: find.byType(RichText)),
          )
          .didExceedMaxLines;
      expect(cut(find.text(long.trim())), isTrue);
      expect(cut(find.textContaining('No date · a very')), isTrue);
      await panel(t, long.trim());
      final sheet = find.byType(TodoDetails);
      for (final text in [long.trim(), '폴더/$name.md']) {
        final full = find.descendant(of: sheet, matching: find.text(text));
        expect(full, findsOneWidget);
        expect(cut(full), isFalse);
      }
    });

    testWidgets('say when a reminder won\'t come', (t) async {
      files.put('a.md', '- [ ] a [remind:: 1 day before, 09:00]');
      await start(t);
      expect(find.textContaining(S.reminderProblem), findsOneWidget);
      await panel(t, 'a');
      expect(find.textContaining('needs a due date'), findsOneWidget);
    });

    testWidgets('are rounded at the ends of each section', (t) async {
      files.put(
        'a.md',
        '- [ ] a 📅 2026-12-29\n- [ ] b 📅 2026-12-30\n- [ ] c 📅 2026-12-30\n'
            '- [ ] d 📅 2026-12-30\n',
      );
      await start(t);
      expect(
        [
          for (final r in t.widgetList<TodoRow>(find.byType(TodoRow)))
            (r.first, r.last),
        ],
        [(true, true), (true, false), (false, false), (false, true)],
      );
    });

    testWidgets('a double tap leaves the panel open', (t) async {
      files.put('a.md', '- [ ] a');
      await start(t);
      final at = t.getCenter(find.text('a'));
      await t.tapAt(at);
      await t.pump(const Duration(milliseconds: 100));
      await t.tapAt(at);
      await settle(t);
      expect(find.byType(TodoDetails), findsOneWidget);
      // After that, a tap beside it closes it.
      await t.tapAt(at);
      await settle(t);
      expect(find.byType(TodoDetails), findsNothing);
    });

    testWidgets('the panel follows changes to the note', (t) async {
      files.put('a.md', '- [ ] a 📅 2026-12-29');
      await start(t);
      await panel(t, 'a');
      files.put('a.md', '- [ ] a 📅 2027-01-05');
      await report(t, 'a.md');
      expect(find.text('Due 2027-01-05'), findsOneWidget);
      expect(find.text('Due 2026-12-29'), findsNothing);
      files.put('a.md', '- [ ] other');
      await report(t, 'a.md');
      expect(find.text(S.reminderGone), findsOneWidget);
      expect(find.text(S.changeDate), findsNothing);
    });

    testWidgets('sound like a button beside a checkbox', (t) async {
      final semantics = t.ensureSemantics();
      files.put('a.md', '- [ ] a 🔁 every day 📅 2026-12-30');
      await start(t);
      final row = t.getSemantics(find.textContaining('Repeats'));
      expect(row.flagsCollection.isButton, isTrue);
      expect(row.label, contains('Today · Repeats'));
      expect(
        row.flagsCollection.isChecked,
        t.getSemantics(find.text(S.todos)).flagsCollection.isChecked,
      );
      semantics.dispose();
    });

    testWidgets('a repeating todo can only be read', (t) async {
      files.put('a.md', '- [ ] a 🔁 every day 📅 2026-12-30');
      await start(t);
      expect(find.textContaining('Today · Repeats · a.md'), findsOneWidget);
      await t.tap(find.byType(TodoRow));
      await settle(t);
      expect(find.text(S.repeating), findsOneWidget);
      expect(find.text(S.changeDate), findsNothing);
      expect(find.text(S.remindMe), findsNothing);
    });
  });

  test('short dates name the year only when it could be mistaken', () {
    expect(S.shortDay('2026-12-30', '2026-12-30'), 'Today');
    expect(S.shortDay('2027-01-04', '2026-12-30'), '4 Jan');
    expect(S.shortDay('2028-02-29', '2026-12-30'), '29 Feb 2028');
    expect(S.shortDay('2025-12-28', '2026-12-30'), '28 Dec 2025');
  });

  testWidgets('backups can be read', (t) async {
    files.put('a.md', '- [ ] a\nbefore');
    await start(t);
    await t.tap(find.byType(Checkbox));
    await settle(t);
    await t.tap(find.byTooltip(S.backups));
    await settle(t);
    await t.tap(find.text('a.md').last);
    await settle(t);
    expect(find.text('- [ ] a\nbefore'), findsOneWidget);
  });
}
