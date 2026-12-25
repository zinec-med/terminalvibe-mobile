import 'dart:convert';

import 'src/rust/api/desktop.dart';

typedef Json = Map<String, dynamic>;

/// What the paired desktop lets the phone do besides chats and terminals. An older desktop has none of it.
class Reach {
  Reach._(this._desktop, Json v)
    : _window = {...List<String>.from(v['window']['methods'] as List)},
      _run = {...List<String>.from(v['do'] as List)},
      os = '${v['window']['os']}';

  static Future<Reach?> of(Desktop d) async {
    final v = await d.can();
    return v == null ? null : Reach._(d, jsonDecode(v) as Json);
  }

  final Desktop _desktop;
  final Set<String> _window, _run;

  /// `linux`, `macos` or `windows`.
  final String os;

  /// Whether this desktop knows it: they needn't be of the same age.
  bool knows(String what) =>
      what.contains(':') ? _run.contains(what) : _window.contains(what);

  /// One of the window's own things: its tabs, menus, settings.
  Future<dynamic> ask(String what, [List<Object?> args = const []]) async =>
      jsonDecode(await _desktop.ask(what: what, args: jsonEncode(args)));

  /// One of the backend's: Git, files, tasks, usage.
  Future<dynamic> run(String what, [List<Object?> args = const []]) async =>
      jsonDecode(await _desktop.run(what: what, args: jsonEncode(args)));
}

List<Json> rows(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is Json) e,
];

/// All workspaces of the desktop's `tree`, the pinned ones first, also those in folders.
List<Json> spacesOf(Json tree) => [
  for (final e in [...rows(tree['pinned']), ...rows(tree['list'])])
    if (e['workspace'] case final Json w) w else ...rows(e['workspaces']),
];
List<String> words(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is String) e,
];

/// Every workspace of the desktop's tree, those in folders too.
Iterable<Json> spacesIn(Json tree) sync* {
  for (final e in [...rows(tree['pinned']), ...rows(tree['list'])]) {
    if (e['groups'] is List) yield e;
    if (e['workspace'] case final Json w) yield w;
    yield* rows(e['workspaces']);
  }
}
