import 'note.dart';

final _link = RegExp(r'\[\[([^\[\]]+)\]\]');

/// What a link points to, without folders, heading or display text.
String _target(String link) {
  final name = link.split('|').first.split('#').first.split('/').last.trim();
  return name.toLowerCase().endsWith('.md')
      ? name.substring(0, name.length - 3)
      : name;
}

/// The names linked in [line], in small letters: Obsidian ignores capitals.
Set<String> linksIn(String line) => {
  for (final m in _link.allMatches(line))
    if (_target(m[1]!).isNotEmpty) _target(m[1]!).toLowerCase(),
};

/// [text] with each link replaced by what Obsidian would call it.
String showLinks(String text) => text.replaceAllMapped(_link, (m) {
  final bar = m[1]!.indexOf('|');
  final shown = bar < 0 ? _target(m[1]!) : m[1]!.substring(bar + 1).trim();
  return shown.isEmpty ? m[1]! : shown;
});

/// Todos sharing a name with [event].
List<Todo> todosOf(Event event, Iterable<Todo> todos) => _of(event, todos);

/// Memos sharing a name with [event].
List<Memo> memosOf(Event event, Iterable<Memo> memos) => _of(event, memos);

List<T> _of<T extends Item>(Event event, Iterable<T> items) {
  final names = event.parsed.names;
  if (names.isEmpty) return [];
  return [
    for (final item in items)
      if (linksIn(item.raw).any(names.contains)) item,
  ];
}

/// Each link in [text] once: what it shows, and what is between its brackets.
List<({String shown, String link})> linksOf(String text) {
  final seen = <String>{};
  return [
    for (final m in _link.allMatches(text))
      if (_target(m[1]!).isNotEmpty && seen.add(_path(m[1]!)))
        (shown: showLinks(m[0]!), link: m[1]!),
  ];
}

/// A link without heading and display text, in small letters.
String _path(String link) {
  final path = link
      .split('|')
      .first
      .split('#')
      .first
      .trim()
      .toLowerCase()
      // Such as `./` or `../`.
      .replaceFirst(RegExp(r'^(?:\.{0,2}/)+'), '');
  return path.endsWith('.md') ? path.substring(0, path.length - 3) : path;
}

/// The event or the note that [link] leads to, or neither. An event comes first
/// if the name is its own. [paths] are the notes.
({Event? event, String? note}) follow(
  String link,
  List<Event> events,
  Iterable<String> paths,
) {
  final name = _target(link).toLowerCase(), address = _path(link);
  final sharing = [
    for (final e in events)
      if (e.parsed.names.contains(name)) e,
  ];
  final own = [
    for (final e in sharing)
      if (nameOf(e, events)?.toLowerCase() == name) e,
  ];
  if (own.length == 1) return (event: own.single, note: null);
  // As in Obsidian: the whole path, or else the shortest that ends with it.
  String? note;
  for (final path in paths) {
    final at = _bare(path).toLowerCase();
    if (at == address) return (event: null, note: path);
    if (!at.endsWith('/$address')) continue;
    if (note == null || path.length < note.length) note = path;
  }
  return (event: note == null ? sharing.firstOrNull : null, note: note);
}

/// The name of a note, from its path.
String noteName(String path) => _bare(path.split('/').last);

String _bare(String path) => path.substring(0, path.length - 3);

/// The notes that can be linked to, each with its link. Two notes with one name
/// get their folder in the link.
List<({String path, String link})> linkable(Iterable<String> paths) {
  final wanted = [
    for (final path in paths)
      if (!path.contains(RegExp(r'[\[\]|#^]'))) path,
  ]..sort();
  final count = <String, int>{};
  for (final path in paths) {
    count.update(noteName(path).toLowerCase(), (n) => n + 1, ifAbsent: () => 1);
  }
  return [
    for (final path in wanted)
      (
        path: path,
        link: count[noteName(path).toLowerCase()]! > 1 && path.contains('/')
            ? '[[${_bare(path)}|${noteName(path)}]]'
            : '[[${noteName(path)}]]',
      ),
  ];
}

/// Events sharing a name with [todo].
List<Event> eventsOf(Todo todo, Iterable<Event> events) {
  final names = linksIn(todo.raw);
  if (names.isEmpty) return [];
  return [
    for (final e in events)
      if (e.parsed.names.any(names.contains)) e,
  ];
}

/// The name to link a todo to [event] by. Null if it has none of its own.
String? nameOf(Event event, Iterable<Event> events) {
  final text = event.parsed.text;
  final links = [for (final m in _link.allMatches(text)) _target(m[1]!)]
    ..removeWhere((name) => name.isEmpty);
  if (links.isEmpty) return null;
  // The whole title is its name.
  if (_link.matchAsPrefix(text)?.end == text.length) return links.single;
  // Otherwise it may also link to people or places that other events have.
  for (final name in links) {
    final key = name.toLowerCase();
    final shared = events.any(
      (e) => !identical(e, event) && e.parsed.names.contains(key),
    );
    if (!shared) return name;
  }
  return null;
}

final _address = RegExp(r'\w+://\S+');

/// As in Obsidian: not only digits.
final _tag = RegExp(
  r'(?<=^|\s)#(?!\d+(?:[\s!@#$%^&*(),.?":{}|<>\[\]]|$))'
  r'[^\s!@#$%^&*(),.?":{}|<>\[\]]+',
);

/// Whether [text] has more than a name can hold: links, web addresses, fields
/// or tags.
bool holdsMore(String text) =>
    text.contains(RegExp(r'[\[\]]')) ||
    text.contains(_address) ||
    text.contains(_tag);

/// An event's [text] once it is called [name]. It becomes the name, unless
/// that would lose something.
String withName(String text, String name) =>
    holdsMore(text) ? '$text [[$name]]' : '[[$name]]';

/// [title] without what has a meaning in links or can't be in a file name.
String cleanName(String title) =>
    showLinks(title)
        .replaceAllMapped(RegExp(r'\[([^\[\]]*)\]\([^()]*\)'), (m) => m[1]!)
        .replaceAll(RegExp(r'\[[^\[\]]*::[^\[\]]*\]'), ' ')
        .replaceAll(_address, ' ')
        .replaceAll(_tag, ' ')
        .replaceAll(RegExp(r'[\[\]|#^\\/:*?"<>]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

/// If [text] is one link, and an event other than [self] has that name, a name
/// that is free. Otherwise null.
String? otherName(String text, String date, List<Event> events, Event? self) {
  final typed = text.trim();
  if (_link.matchAsPrefix(typed)?.end != typed.length) return null;
  final others = events.where((e) => !identical(e, self));
  final names = linksIn(typed);
  if (!others.any((e) => e.parsed.names.any(names.contains))) return null;
  return suggestName(typed, date, others);
}

/// A name for an event called [title], with its date if the name is taken.
String suggestName(String title, String date, Iterable<Event> events) {
  final taken = {for (final e in events) ...e.parsed.names};
  final name = cleanName(title);
  bool free(String s) => !taken.contains(s.toLowerCase());
  if (free(name)) return name;
  final short = '$name ${date.substring(5)}', long = '$name $date';
  if (free(short)) return short;
  if (free(long)) return long;
  var n = 2;
  while (!free('$long ($n)')) {
    n++;
  }
  return '$long ($n)';
}
