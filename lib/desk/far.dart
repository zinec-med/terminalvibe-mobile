import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'files.dart';
import 'kit.dart';
import 'live.dart';

/// The menu that the right mouse button opens on the desktop, with all that is in it.
Future<void> farMenu(
  BuildContext context,
  Session s,
  String kind,
  String id, {
  String lane = '',
  required String title,
}) async {
  final v = await attempt(
    context,
    () async => await s.far.ask('menu', [kind, id, lane]) as Json,
  );
  if (v != null && context.mounted) await follow(context, s, v, title: title);
}

/// Goes on with what the desktop asks after something was done there: a menu, a question, a file, until nothing is open.
Future<void> follow(
  BuildContext context,
  Session s,
  Json state, {
  String title = '',
}) async {
  final far = s.far;
  var v = state;
  while (true) {
    if (!context.mounted) return;
    takeCopy(context, s, v);
    Json? next;
    if (v['wish'] is Json) {
      next = await grant(context, s, v['wish'] as Json);
    } else if (v['dialog'] is Json) {
      next = await _dialog(context, s, v['dialog'] as Json);
    } else if (v['menu'] is List) {
      final pick = await _menu(context, rows(v['menu']), title);
      if (pick == null) return;
      if (!context.mounted) return;
      next = await attempt(
        context,
        () async => await far.ask('pick', pick) as Json,
      );
    } else {
      s.desktop.refresh();
      // Something that only its window shows.
      if (v['sheet'] == true && context.mounted) {
        await push(context, LiveScreen(session: s));
      }
      return;
    }
    if (next == null) return;
    v = next;
  }
}

/// What was copied on the desktop by the phone's hand belongs on the phone, too.
void takeCopy(BuildContext context, Session s, Json v) {
  final c = v['copied'];
  if (c is! Json) return;
  final n = c['n'] as int;
  if (n == s.copied) return;
  s.copied = n;
  Clipboard.setData(ClipboardData(text: '${c['text']}'));
  say(context, 'Copied');
}

/// A file the desktop asks for: one of its own, or one from the phone.
Future<Json?> grant(BuildContext context, Session s, Json wish) async {
  final folder = wish['folder'] == true, many = wish['many'] == true;
  final kinds = words(wish['kinds']);
  final from = folder
      ? 'desktop'
      : await showSheet<String>(
          context,
          (c) => ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            children: [
              SheetHead('${wish['title']}'),
              Tiles(
                children: [
                  ChoiceTile(
                    leading: const Icon(LucideIcons.monitor, size: 20),
                    title: 'From the desktop',
                    subtitle: 'A file on that computer',
                    onTap: () => Navigator.pop(c, 'desktop'),
                  ),
                  ChoiceTile(
                    leading: const Icon(LucideIcons.smartphone, size: 20),
                    title: 'From this phone',
                    subtitle: 'It is copied to the desktop',
                    onTap: () => Navigator.pop(c, 'phone'),
                  ),
                ],
              ),
            ],
          ),
        );
  List<String>? paths;
  if (!context.mounted) return null;
  if (from == 'desktop') {
    paths = await push<List<String>>(
      context,
      FolderScreen(
        session: s,
        choose: (folder: folder, many: many, kinds: kinds),
        title: '${wish['title']}',
      ),
    );
  } else if (from == 'phone') {
    paths = await attempt(context, () => upload(s, many: many, kinds: kinds));
  }
  if (!context.mounted) return null;
  return attempt(
    context,
    () async => await s.far.ask('chosen', [paths]) as Json,
  );
}

/// Files of the phone, put among the desktop's temporary ones. Their paths there.
Future<List<String>> upload(
  Session s, {
  bool many = false,
  List<String> kinds = const [],
}) async {
  final groups = [
    if (kinds.isNotEmpty)
      XTypeGroup(
        label: 'Files',
        extensions: kinds,
        mimeTypes: [for (final k in kinds) ?_mimes[k]],
        uniformTypeIdentifiers: const ['public.data'],
      )
    else
      const XTypeGroup(label: 'Files', uniformTypeIdentifiers: ['public.data']),
  ];
  final l = many
      ? await openFiles(acceptedTypeGroups: groups)
      : [?await openFile(acceptedTypeGroups: groups)];
  return [
    for (final f in l)
      await s.desktop.upload(name: f.name, bytes: await f.readAsBytes()),
  ];
}

const _mimes = {
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
  'json': 'application/json',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'woff': 'font/woff',
  'woff2': 'font/woff2',
};

/// Which item of a menu: its place, and the place in its own menu.
Future<List<int?>?> _menu(BuildContext context, List<Json> l, String title) =>
    showSheet<List<int?>>(context, (c) => _Menu(items: l, title: title));

class _Menu extends StatefulWidget {
  const _Menu({required this.items, required this.title});
  final List<Json> items;
  final String title;
  @override
  State<_Menu> createState() => _MenuState();
}

class _MenuState extends State<_Menu> {
  int? _in;

  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    final l = _in == null ? widget.items : rows(widget.items[_in!]['sub']);
    // Lines between them make groups.
    final groups = <List<(int, Json)>>[[]];
    for (final (i, m) in l.indexed) {
      if (m['sep'] == true && groups.last.isNotEmpty) groups.add([]);
      if ('${m['label']}'.isNotEmpty) groups.last.add((i, m));
    }
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
      children: [
        Row(
          children: [
            if (_in != null)
              IconBtn(
                LucideIcons.chevronLeft,
                label: 'Back',
                onTap: () => setState(() => _in = null),
              ),
            Expanded(
              child: SheetHead(
                _in == null ? widget.title : '${widget.items[_in!]['label']}',
              ),
            ),
          ],
        ),
        for (final g in groups)
          if (g.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Tiles(
                children: [
                  for (final (i, m) in g)
                    () {
                      final sub = rows(m['sub']).isNotEmpty;
                      final off = m['off'] == true && !sub;
                      final bad = m['bad'] == true;
                      final ink = off
                          ? t.dim
                          : bad
                          ? t.bad
                          : t.muted;
                      return Opacity(
                        opacity: off && m['on'] != true ? 0.5 : 1,
                        child: ChoiceTile(
                          leading: m['logo'] is String
                              ? AgentIcon('${m['logo']}', size: 20)
                              : Icon(
                                  sign(m['icon']) ?? LucideIcons.dot,
                                  size: 20,
                                  color: ink,
                                ),
                          title: '${m['label']}',
                          tint: bad ? t.bad : null,
                          on: m['on'] == true || m['check'] == true,
                          trailing: sub
                              ? Icon(
                                  LucideIcons.chevronRight,
                                  size: 18,
                                  color: t.dim,
                                )
                              : null,
                          onTap: off
                              ? null
                              : sub
                              ? () => setState(() => _in = i)
                              : () => Navigator.pop(
                                  context,
                                  _in == null ? [i, null] : [_in, i],
                                ),
                        ),
                      );
                    }(),
                ],
              ),
            ),
      ],
    );
  }
}

Future<Json?> _dialog(BuildContext context, Session s, Json d) async {
  final a = await showSheet<Json>(
    context,
    tall: d['color'] != null || d['icon'] is Json,
    (_) => _Dialog(d),
  );
  if (!context.mounted) return null;
  return attempt(
    context,
    () async => await s.far.ask('answer', [a != null, a]) as Json,
  );
}

const _swatches = [
  '',
  '#f38ba8',
  '#fab387',
  '#f9e2af',
  '#a6e3a1',
  '#89b4fa',
  '#cba6f7',
  '#f5c2e7',
];

class _Dialog extends StatefulWidget {
  const _Dialog(this.d);
  final Json d;
  @override
  State<_Dialog> createState() => _DialogState();
}

class _DialogState extends State<_Dialog> {
  late final Json d = widget.d;
  late final _text = TextEditingController(text: '${d['text'] ?? ''}');
  late String? _color = d['color'] as String?;
  late bool? _again = d['again'] as bool?;
  late String? _icon = switch ((d['icon'] as Json?)?['value']) {
    {'lucide': final String n} => n,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _yes() => Navigator.pop(context, <String, dynamic>{
    if (d['text'] != null) 'text': _text.text.trim(),
    'color': ?_color,
    'again': ?_again,
    'icon': ?_icon,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    final title = d['title'] as String?, label = '${d['label'] ?? ''}'.trim();
    final field = d['text'] != null, bad = d['danger'] == true;
    final glyphs = d['icon'] is Json && (d['icon'] as Json)['picture'] != true;
    final procs = rows(d['procs']);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      children: [
        Text(
          title ?? label,
          style: const TextStyle(
            fontSize: 20,
            letterSpacing: -0.3,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (title != null && label.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(fontSize: 15, height: 1.45, color: t.muted),
          ),
        ],
        for (final p in procs)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                AgentIcon('${p['bin'] ?? ''}', size: 19),
                const SizedBox(width: 12),
                Expanded(child: Text('${p['name']}')),
                Text('${p['meta'] ?? ''}', style: TextStyle(color: t.dim)),
              ],
            ),
          ),
        if ('${d['tail'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            '${d['tail']}',
            style: TextStyle(fontSize: 14.5, height: 1.4, color: t.muted),
          ),
        ],
        if (field) ...[
          const SizedBox(height: 16),
          TextField(
            controller: _text,
            autofocus: true,
            onSubmitted: (_) => _yes(),
            decoration: InputDecoration(hintText: d['hint'] as String?),
          ),
        ],
        if (_color != null) ...[
          const SizedBox(height: 18),
          _eight([
            for (final c in _swatches)
              Tap(
                label: c.isEmpty ? 'No colour' : c,
                onTap: () => setState(() => _color = c),
                child: Container(
                  decoration: ShapeDecoration(
                    color: paint(c) ?? t.hover,
                    shape: squircle(
                      14,
                      side: BorderSide(
                        color: _color == c ? t.text : Colors.transparent,
                        width: 2.4,
                        strokeAlign: 2,
                      ),
                    ),
                  ),
                  child: c.isEmpty
                      ? Icon(LucideIcons.ban, size: 17, color: t.dim)
                      : null,
                ),
              ),
          ]),
        ],
        if (glyphs) ...[
          const SizedBox(height: 18),
          _eight([
            for (final n in ['', ...workspaceSigns])
              Tap(
                label: n.isEmpty ? 'No icon' : n,
                onTap: () => setState(() => _icon = n),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: (_icon ?? '') == n ? t.active : null,
                    shape: squircle(14),
                  ),
                  child: Icon(
                    n.isEmpty ? LucideIcons.ban : sign(n)!,
                    size: 20,
                    color: (_icon ?? '') == n
                        ? paint(_color) ?? t.text
                        : t.muted,
                  ),
                ),
              ),
          ]),
        ],
        if (_again != null) ...[
          const SizedBox(height: 14),
          Tap(
            onTap: () => setState(() => _again = !_again!),
            child: Row(
              children: [
                Icon(
                  _again! ? LucideIcons.squareCheck : LucideIcons.square,
                  size: 20,
                  color: _again! ? t.accent : t.dim,
                ),
                const SizedBox(width: 12),
                const Expanded(child: Text('Don’t ask again')),
              ],
            ),
          ),
        ],
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: _yes,
                style: bad
                    ? FilledButton.styleFrom(
                        backgroundColor: t.bad,
                        foregroundColor: t.onAccent,
                      )
                    : null,
                child: Text('${d['ok']}'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Colours and icons stand in the same eight columns.
  Widget _eight(List<Widget> l) => GridView.count(
    crossAxisCount: 8,
    mainAxisSpacing: 9,
    crossAxisSpacing: 9,
    shrinkWrap: true,
    padding: EdgeInsets.zero,
    physics: const NeverScrollableScrollPhysics(),
    children: l,
  );
}
