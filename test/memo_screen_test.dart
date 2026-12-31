import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handle/core/vault.dart';
import 'package:handle/core/vault_files.dart';
import 'package:handle/home.dart';
import 'package:handle/strings.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_files.dart';

const month = 'events/2026-12.md';
const file = Vault.memoFile;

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

  Future<void> open(WidgetTester t) async {
    await start(t);
    await tap(t, S.memos);
  }

  testWidgets('memos show newest first, with links that open', (t) async {
    files
      ..put(file, '- old [[wine]] [[nothing]] ^id1\n- new\n  second [[ALM]]\n')
      ..put('drinks/Wine.md', 'x')
      ..put(month, '- [[ALM]] [event:: 2026-12-29]\n');
    await open(t);
    final first = t.getTopLeft(find.text('new\nsecond ALM')).dy;
    expect(first, lessThan(t.getTopLeft(find.text('old wine nothing')).dy));
    await tap(t, find.widgetWithText(TextButton, 'wine'));
    expect(opened, ['drinks/Wine.md']);
    await tap(t, find.widgetWithText(TextButton, 'nothing'));
    expect(find.text(S.noTarget('nothing')), findsOneWidget);
    expect(opened, hasLength(1));
    await tap(t, find.widgetWithText(TextButton, 'ALM'));
    expect(find.byTooltip(S.editEvent), findsOneWidget);
    expect(files.writes + files.creates, 0);
  });

  testWidgets('a memo of several lines is added once', (t) async {
    await open(t);
    expect(find.text(S.noMemos), findsOneWidget);
    await tap(t, find.byTooltip(S.newMemo));
    await t.enterText(find.byType(TextField), 'a\nb');
    await t.pump();
    await t.tap(find.text(S.save));
    await t.tap(find.text(S.save), warnIfMissed: false);
    await settle(t);
    expect(files.text(file), '- a\n  b\n');
    expect(find.byType(TextField), findsNothing);
    expect(find.text('a\nb'), findsOneWidget);
    await tap(t, find.byTooltip(S.newMemo));
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '');
  });

  testWidgets('a half-typed memo survives a restart', (t) async {
    await open(t);
    await tap(t, find.byTooltip(S.newMemo));
    await t.enterText(find.byType(TextField), 'half\ntyped');
    await t.pumpWidget(const SizedBox());
    await open(t);
    await tap(t, find.byTooltip(S.newMemo));
    expect(find.text('half\ntyped'), findsOneWidget);
  });

  testWidgets('a refused memo keeps the text and says why', (t) async {
    await open(t);
    await tap(t, find.byTooltip(S.newMemo));
    await t.enterText(find.byType(TextField), '[ ] a');
    await t.pump();
    await tap(t, S.save);
    expect(find.textContaining('would count as a todo'), findsOneWidget);
    expect(find.text('[ ] a'), findsOneWidget);
  });

  testWidgets('"Link" finds notes and events, and names an event', (t) async {
    files
      ..put('drinks/와인.md', 'x')
      ..put(month, '- Tasting [event:: 2027-01-05]\n');
    await open(t);
    await tap(t, find.byTooltip(S.newMemo));
    await t.enterText(find.byType(TextField), 'good');
    await t.pump();
    await tap(t, S.link);
    expect(find.text('Tasting'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, S.searchLinks), '와');
    await t.pump();
    expect(find.text('Tasting'), findsNothing);
    await tap(t, '와인');
    expect(find.text('good [[와인]]'), findsOneWidget);
    await tap(t, S.link);
    await tap(t, 'Tasting');
    await tap(t, find.widgetWithText(FilledButton, S.save).last);
    expect(files.text(month), '- [[Tasting]] [event:: 2027-01-05]\n');
    expect(find.text('good [[와인]] [[Tasting]]'), findsOneWidget);
    await tap(t, S.save);
    expect(files.text(file), '- good [[와인]] [[Tasting]]\n');
    expect(files.notes.keys, isNot(contains('Tasting.md')));
  });

  testWidgets('a memo can be changed, and deleted after asking', (t) async {
    files.put(file, '- a\n  b\n- c\n');
    await open(t);
    await tap(t, 'a\nb');
    await t.enterText(find.byType(TextField), 'a\nB');
    await t.pump();
    await tap(t, S.save);
    expect(files.text(file), '- a\n  B\n- c\n');
    await tap(t, find.byTooltip(S.more).last);
    await tap(t, S.deleteMemo);
    await tap(t, S.cancel);
    expect(files.text(file), '- a\n  B\n- c\n');
    await tap(t, find.byTooltip(S.more).last);
    await tap(t, S.deleteMemo);
    await tap(t, S.delete);
    expect(files.text(file), '- c\n');
    expect(find.text(S.memoDeleted), findsOneWidget);
  });

  testWidgets('an event lists its memos and adds one', (t) async {
    files
      ..put(month, '- ALM [event:: 2026-12-29]\n')
      ..put(file, '- other\n');
    await start(t);
    await tap(t, S.calendar);
    await tap(t, 'ALM');
    expect(find.text(S.noEventMemos), findsOneWidget);
    await tap(t, S.newMemo);
    await tap(t, find.widgetWithText(FilledButton, S.save));
    expect(files.text(month), '- [[ALM]] [event:: 2026-12-29]\n');
    // Closing it without typing leaves nothing behind.
    expect(find.text(' [[ALM]]'), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle(t);
    await tap(t, S.newMemo);
    await t.enterText(find.byType(TextField), 'bring it [[ALM]]');
    await t.pump();
    await tap(t, S.save);
    expect(files.text(file), '- other\n- bring it [[ALM]]\n');
    expect(find.text('bring it ALM'), findsOneWidget);
    expect(find.text(S.noEventMemos), findsNothing);
    expect(find.widgetWithText(TextButton, 'ALM'), findsNothing);
  });

  testWidgets('a failure to name an event shows over the form', (t) async {
    files.put(month, '- Tasting [event:: 2027-01-05]\n');
    await open(t);
    await tap(t, find.byTooltip(S.newMemo));
    await tap(t, S.link);
    await tap(t, 'Tasting');
    files.put(month, '- Other [event:: 2027-01-05]\n');
    await tap(t, find.widgetWithText(FilledButton, S.save).last);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('this line changed'), findsOneWidget);
  });

  testWidgets('typing goes before a block ID', (t) async {
    files.put(file, '- a ^id\n');
    await open(t);
    await tap(t, 'a');
    final field = t.widget<TextField>(find.byType(TextField));
    expect(field.controller!.selection.baseOffset, 1);
  });

  testWidgets('a memo changed meanwhile says how to go on', (t) async {
    files.put(file, '- a\n');
    await open(t);
    await tap(t, 'a');
    await t.enterText(find.byType(TextField), 'mine');
    await t.pump();
    files.put(file, '- theirs\n');
    await tap(t, S.save);
    expect(find.text(S.memoChanged), findsOneWidget);
    expect(find.text('mine'), findsOneWidget);
    expect(files.text(file), '- theirs\n');
  });

  testWidgets('a half-typed memo keeps no link of an event left again', (
    t,
  ) async {
    files.put(month, '- [[ALM]] [event:: 2026-12-29]\n');
    await open(t);
    await tap(t, find.byTooltip(S.newMemo));
    await t.enterText(find.byType(TextField), 'shopping');
    await t.binding.handlePopRoute();
    await settle(t);
    await tap(t, S.calendar);
    await tap(t, 'ALM');
    await tap(t, S.newMemo);
    expect(find.text('shopping [[ALM]]'), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle(t);
    await t.binding.handlePopRoute();
    await settle(t);
    await tap(t, S.memos);
    await tap(t, find.byTooltip(S.newMemo));
    expect(find.text('shopping'), findsOneWidget);
  });
}
