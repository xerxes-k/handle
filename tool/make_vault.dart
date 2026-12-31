// ignore_for_file: avoid_print
// Makes a vault of invented notes: dart run tool/make_vault.dart <new folder> [count]
import 'dart:convert';
import 'dart:io';
import 'dart:math';

const _words = [
  'call', 'broker', 'slides', 'wine', 'review', 'garden', 'ticket', 'budget',
  '회의', '준비', '보고서', '장보기', '전화하기', '여행', //
  '会议', '准备', '报告', '买菜', '打电话', '旅行',
];
const _folders = [
  '',
  'diary/2026',
  'work/project a',
  '업무/회의록',
  '工作/笔记',
  'x/y/z/deep',
];

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('Usage: dart run tool/make_vault.dart <new folder> [count]');
    exit(64);
  }
  final root = Directory(args[0]);
  if (root.existsSync()) {
    stderr.writeln('${root.path} already exists. Give a new folder.');
    exit(1);
  }
  final count = args.length > 1 ? int.parse(args[1]) : 3000;
  final open = makeVault(root, count);
  print('$count notes, $open open todos in ${root.path}');
}

/// Always makes the same notes. Returns the number of open todos Handle should
/// list.
int makeVault(Directory root, int count) {
  final rnd = Random(1);
  var open = 0;
  String text() => List.generate(
    2 + rnd.nextInt(6),
    (_) => _words[rnd.nextInt(_words.length)],
  ).join(' ');
  String date() =>
      '2026-${'${1 + rnd.nextInt(12)}'.padLeft(2, '0')}-${'${1 + rnd.nextInt(28)}'.padLeft(2, '0')}';

  void put(String path, List<int> bytes) => File('${root.path}/$path')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes);

  for (var i = 0; i < count; i++) {
    final lines = <String>[];
    if (rnd.nextInt(3) == 0) {
      lines.addAll(['---', 'title: ${text()}', '- [ ] not a todo', '---']);
    }
    lines.add('# ${text()}');
    // Mostly short notes, with a few long ones.
    final length = rnd.nextInt(40) == 0 ? 1500 : 5 + rnd.nextInt(60);
    for (var n = 0; n < length; n++) {
      final mark = const ['-', '*', '+', '1.', '2)'][rnd.nextInt(5)];
      final indent = const ['', '', '  ', '\t', '\t\t'][rnd.nextInt(5)];
      switch (rnd.nextInt(24)) {
        case 0:
          final due = rnd.nextBool() ? ' 📅 ${date()}' : '';
          final repeat = rnd.nextInt(12) == 0 ? ' 🔁 every week' : '';
          final id = rnd.nextInt(12) == 0 ? ' ^id$n' : '';
          lines.add('$indent$mark [ ] ${text()}$repeat$due$id');
          open++;
        case 1:
          lines.add('$indent$mark [x] ${text()} ✅ ${date()}');
        case 2:
          lines.add('$indent$mark [-] ${text()}');
        case 3:
          lines.addAll(['```', '- [ ] in code', '```']);
        case 4:
          lines.add('');
        case 5:
          final last = rnd.nextInt(6) == 0 ? ' [end:: 2027-01-05]' : '';
          final hour = 8 + rnd.nextInt(10);
          final time = rnd.nextBool()
              ? ' [time:: $hour:00-${hour + 1}:30]'
              : '';
          final link = rnd.nextInt(4) == 0 ? ' [[${text()}]]' : '';
          lines.add(
            '$indent$mark ${text()}$link [event:: ${date()}]$last$time',
          );
        case < 9:
          lines.add('$indent$mark ${text()} [[${text()}]]');
        default:
          lines.add('${text()} ${text()} ${text()}');
      }
    }
    final body = lines.join(rnd.nextInt(8) == 0 ? '\r\n' : '\n');
    final folder = _folders[rnd.nextInt(_folders.length)];
    put('${folder.isEmpty ? '' : '$folder/'}${text()} $i.md', [
      if (rnd.nextInt(20) == 0) ...[0xEF, 0xBB, 0xBF],
      ...utf8.encode(rnd.nextBool() ? '$body\n' : body),
    ]);
  }
  put('.obsidian/hidden.md', utf8.encode('- [ ] hidden'));
  put('.trash/deleted.md', utf8.encode('- [ ] deleted'));
  put('images/picture.png', [0x89, 0x50]);
  return open;
}
