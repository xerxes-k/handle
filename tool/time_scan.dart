// ignore_for_file: avoid_print
// Times reading a vault on this computer: dart run tool/time_scan.dart <folder>
import 'dart:io';

import 'package:handle/core/backups.dart';
import 'package:handle/core/vault.dart';

import 'dir_files.dart';

Future<void> main(List<String> args) async {
  final unused = Directory('${Directory.systemTemp.path}/handle-unused');
  final vault = Vault(DirFiles(Directory(args.single)), Backups(unused));
  for (final name in ['First scan', 'Refresh']) {
    final r = await vault.scan();
    final open = vault.todos.where((t) => !t.parsed.done).length;
    print(
      '$name: ${r.time.inMilliseconds} ms, ${r.notes} notes, '
      '${r.reread} read, $open open todos',
    );
  }
}
