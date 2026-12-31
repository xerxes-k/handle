// Checks Vault.kt and its link to Dart on the emulator, where the ordinary
// tests can't reach. It needs the made-up vault HandleTest to be picked in
// Handle first, and refuses any other folder. It leaves a few notes and
// folders named device-test-* there, and an events/2001-01.md.
//
//   fvm flutter build apk --debug --target-platform android-x64 \
//     -t tool/device_test.dart
//   adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-debug.apk
//   adb -s emulator-5554 shell am start -n dev.handle.handle/.MainActivity
//   adb -s emulator-5554 logcat -s flutter
import 'dart:convert';
import 'dart:typed_data';

import 'package:handle/android_vault.dart';
import 'package:handle/core/backups.dart';
import 'package:handle/core/event_line.dart';
import 'package:handle/core/note.dart';
import 'package:handle/core/vault.dart';
import 'package:handle/core/vault_files.dart';
import 'package:material_ui/material_ui.dart';

final _lines = ValueNotifier<String>('Running');

void _log(String line) {
  debugPrint(line);
  _lines.value += '\n$line';
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MaterialApp(
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            child: ValueListenableBuilder(
              valueListenable: _lines,
              builder: (_, text, _) => Text(text),
            ),
          ),
        ),
      ),
    ),
  );
  var failed = 0;
  Future<void> check(String what, Future<bool> Function() test) async {
    Object? error;
    var ok = false;
    try {
      ok = await test();
    } catch (e) {
      error = e;
    }
    if (!ok) failed++;
    _log('${ok ? 'PASS' : 'FAIL'} $what${error == null ? '' : ' ($error)'}');
  }

  final v = await AndroidVault.saved();
  if (v == null || v.name != 'HandleTest') {
    return _log('DEVICE TEST REFUSED: pick the HandleTest folder first');
  }
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final note = 'device-test-$stamp.md';
  final wrong = 'device-test-$stamp-missing.md';
  Uint8List u(String s) => utf8.encode(s);
  Future<bool> holds(String s) async => sameBytes(await v.read(note), u(s));
  Future<bool> throws<E extends Object>(Future<void> Function() action) async {
    try {
      await action();
      return false;
    } on E {
      return true;
    }
  }

  Future<bool> listed(String name) async =>
      (await v.list()).any((s) => s.path == name);

  await check('create makes one empty note with exactly this name', () async {
    await v.create(note);
    return await holds('') && await listed(note);
  });
  await check('write fills it', () async {
    await v.write(note, u('가 one\r\n'), expected: u(''));
    return holds('가 one\r\n');
  });
  await check('create leaves an existing note alone', () async {
    final refused = await throws<NoteChanged>(() => v.create(note));
    final copies = (await v.list()).where((s) => s.path.contains('$stamp'));
    return refused && await holds('가 one\r\n') && copies.length == 1;
  });
  for (final (what, expected) in [
    ('one byte different', '가 onE\r\n'),
    ('shorter', '가 one\r\n+'),
    ('longer', '가 one'),
  ]) {
    await check('write refuses a note that is $what', () async {
      return await throws<NoteChanged>(
            () => v.write(note, u('no'), expected: u(expected)),
          ) &&
          await holds('가 one\r\n');
    });
  }
  await check('write makes it longer, then shorter', () async {
    await v.write(note, u('longer than it was'), expected: u('가 one\r\n'));
    final longer = await holds('longer than it was');
    await v.write(note, u('short'), expected: u('longer than it was'));
    return longer && await holds('short');
  });
  await check('write never creates a missing note', () async {
    return await throws<NoteMissing>(
          () => v.write(wrong, u('x'), expected: u('')),
        ) &&
        !await listed(wrong);
  });
  await check('a folder that was not picked is refused', () async {
    final other = AndroidVault(
      v.id.replaceFirst('HandleTest', 'HandleOther'),
      'HandleOther',
    );
    return await throws<VaultLost>(() => other.read(note)) &&
        await throws<VaultLost>(
          () => other.write(note, u('x'), expected: u('short')),
        ) &&
        await throws<VaultLost>(() => other.create(wrong)) &&
        await throws<VaultLost>(() => other.list()) &&
        await holds('short');
  });
  final allFiles = await AndroidVault.allFiles() ?? false;
  _log('  all files access: $allFiles');
  await check('peek reads what read does', () async {
    return sameBytes(await v.peek(note), u('short')) &&
        await throws<NoteMissing>(() => v.peek(wrong));
  });
  final outside = AndroidVault(
    v.id.replaceFirst('HandleTest', 'HandleOutside'),
    'HandleOutside',
  );
  for (final (where, path) in [
    (v, '../HandleOutside/secret.md'),
    (v, 'x/../../HandleOutside/secret.md'),
    (v, '/etc/hosts'),
    (v, '/sdcard/Documents/HandleOutside/secret.md'),
    (outside, 'secret.md'),
  ]) {
    await check('peek refuses $path in ${where.name}', () async {
      return throws<Object>(() => where.peek(path));
    });
  }
  if (allFiles) {
    await check('a write is reported, and peek sees it at once', () async {
      final reports = <String?>[];
      AndroidVault.listen(reports.add);
      var fresh = true;
      for (var i = 0; i < 50; i++) {
        await v.write(note, u('no $i'), expected: await v.read(note));
        fresh = fresh && sameBytes(await v.peek(note), u('no $i'));
      }
      await v.write(note, u('short'), expected: u('no 49'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      AndroidVault.listen(null);
      return fresh && reports.isNotEmpty && reports.every((p) => p == note);
    });
  }
  await check('write never empties the note first', () async {
    final a = Uint8List(400000)..fillRange(0, 400000, 97);
    final b = Uint8List(400100)..fillRange(0, 400100, 98);
    await v.write(note, a, expected: u('short'));
    var writing = true, reads = 0, shortest = a.length;
    Future<void> reader() async {
      while (writing) {
        final n = (await v.read(note)).length;
        reads++;
        if (n < shortest) shortest = n;
      }
    }

    final readers = [for (var i = 0; i < 4; i++) reader()];
    try {
      for (var i = 0; i < 100; i++) {
        await v.write(note, b, expected: a);
        await v.write(note, a, expected: b);
      }
    } finally {
      writing = false;
      await Future.wait(readers);
    }
    _log('  $reads reads during 200 writes, shortest $shortest');
    return reads > 100 && shortest == a.length;
  });
  await check('add, date and tick through the real files', () async {
    final size = (await v.read(note)).length;
    await v.write(
      note,
      u('- [ ] 회의 ^x\r\nend'),
      expected: Uint8List(size)..fillRange(0, size, 97),
    );
    final vault = Vault(
      v,
      Backups(await AndroidVault.backupDir()),
      now: () => DateTime(2026, 12, 30),
    );
    await vault.scan();
    final text = 'device-test $stamp';
    if (await vault.add(text) != EditResult.saved) return false;
    final added = utf8.decode(await v.read(Vault.todoFile));
    Todo it() => vault.todos.singleWhere((t) => t.path == note);
    if (await vault.setDue(it(), '2027-03-01') != EditResult.saved) {
      return false;
    }
    if (!await holds('- [ ] 회의 📅 2027-03-01 ^x\r\nend')) return false;
    if (await vault.setDone(it(), true) != EditResult.saved) return false;
    if (!await holds('- [x] 회의 📅 2027-03-01 ✅ 2026-12-30 ^x\r\nend')) {
      return false;
    }
    await vault.setDone(it(), false);
    await vault.setDue(it(), null);
    return added.trimRight().endsWith('- [ ] $text') &&
        await holds('- [ ] 회의 ^x\r\nend');
  });
  await check('create makes the folder too, once', () async {
    final a = 'device-test-$stamp/a.md', b = 'device-test-$stamp/b.md';
    await v.create(a);
    await v.create(b);
    final made = [
      for (final s in await v.list())
        if (s.path.contains('$stamp') && s.path != note) s.path,
    ]..sort();
    return made.join(' ') == '$a $b' &&
        await throws<NoteChanged>(() => v.create(a)) &&
        (await v.read(a)).isEmpty;
  });
  for (final path in [
    '.device-test-$stamp/a.md', '../device-test-$stamp.md', //
    'x/../device-test-$stamp-up.md', '/device-test-$stamp-top.md',
  ]) {
    await check('create refuses $path', () async {
      final before = (await v.list()).length;
      return await throws<Object>(() => v.create(path)) &&
          (await v.list()).length == before;
    });
  }
  await check(
    'add, change and delete an event through the real files',
    () async {
      final vault = Vault(v, Backups(await AndroidVault.backupDir()));
      await vault.scan();
      const When when = (date: '2001-01-02', until: null, start: 540, end: 600);
      final file = Vault.eventFile(when.date);
      final text = '회의 $stamp';
      if (await vault.addEvent(text, when) != EditResult.saved) return false;
      final added = utf8.decode(await v.read(file));
      Event it() => vault.events.singleWhere((e) => e.parsed.text == text);
      const When longer = (
        date: '2001-02-02', until: '2001-02-04', start: null, end: null, //
      );
      if (await vault.changeEvent(it(), text, longer) != EditResult.saved) {
        return false;
      }
      final changed = utf8.decode(await v.read(file));
      if (await vault.deleteEvent(it()) != EditResult.saved) return false;
      final line = '- $text [event:: 2001-01-02] [time:: 09:00-10:00]\n';
      return added.endsWith(line) &&
          changed.endsWith(
            '- $text [event:: 2001-02-02] [end:: 2001-02-04]\n',
          ) &&
          utf8.decode(await v.read(file)) ==
              added.substring(0, added.length - line.length);
    },
  );
  _log('DEVICE TEST DONE: $failed failed');
}
