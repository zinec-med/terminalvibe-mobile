import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../screens/terminal.dart';
import '../src/rust/api/types.dart' show TerminalRow;
import 'far.dart';
import 'kit.dart';
import 'live.dart';
import 'page.dart';

/// Asks the window for something and goes on with what it asks back.
Future<bool> does(
  BuildContext context,
  Session s,
  String what, [
  List<Object?> args = const [],
]) async {
  final v = await attempt(context, () => s.far.ask(what, args));
  if (v is Json && context.mounted) await follow(context, s, v);
  return v != null;
}

/// A tab as the phone shows it best: a chat, a terminal, a page.
Future<void> openTab(BuildContext context, Session s, Json w, Json tab) async {
  final id = '${tab['id']}';
  switch (tab['kind']) {
    case 'chat':
      Scope.of(context).openThread('${tab['thread'] ?? id}');
    case 'web':
      await push(context, PageScreen(session: s, id: id, ws: '${w['id']}'));
    default:
      await push(
        context,
        TerminalScreen(
          session: s,
          row: TerminalRow(
            id: id,
            workspaceId: '${w['id']}',
            workspace: '${w['label']}',
            label: '${tab['label']}',
            cwd: '${tab['cwd'] ?? ''}',
            shell: '${tab['shell'] ?? ''}',
            locked: tab['locked'] == true,
            updated: 0,
          ),
        ),
      );
  }
}

Future<void> newOnDesktop(BuildContext context, Session s) => showActions(
  context,
  'New on the desktop',
  [
    for (final (icon, name, what) in const [
      (LucideIcons.squareTerminal, 'Terminal', 'terminal'),
      (LucideIcons.globe, 'Browser tab', 'web'),
      (LucideIcons.messagesSquare, 'Chat', 'chat'),
      (LucideIcons.layoutGrid, 'Workspace', 'workspace'),
      (LucideIcons.folderPlus, 'Folder of workspaces', 'folder'),
    ])
      (
        icon,
        name,
        () async {
          final v = await attempt(
            context,
            () async => await s.far.ask('new', [what]) as Json,
          );
          if (v == null || !context.mounted) return;
          if (v['dialog'] != null) return follow(context, s, v);
          s.desktop.refresh();
          // It is there now: on to it.
          if (what == 'folder' || what == 'workspace') return;
          final tree = await attempt(
            context,
            () async => await s.far.ask('tree') as Json,
          );
          final tab = tree == null ? null : pageIn(tree, '${v['tab']}');
          if (tab != null && context.mounted) {
            await openTab(context, s, {'id': v['workspace'], 'label': ''}, tab);
          }
        },
      ),
  ],
);

/// All workspaces, in their folders, with what is open in them.
class SpacesScreen extends StatefulWidget {
  const SpacesScreen({super.key, required this.session});
  final Session session;
  @override
  State<SpacesScreen> createState() => _SpacesScreenState();
}

class _SpacesScreenState extends State<SpacesScreen> {
  final _open = <String>{}, _shut = <String>{};
  int _n = 0;

  Session get s => widget.session;
  void _again() => setState(() => _n++);

  Future<void> _do(String what, [List<Object?> args = const []]) async {
    await does(context, s, what, args);
    if (mounted) _again();
  }

  Future<void> _menu(
    String kind,
    String id,
    String title, [
    String lane = '',
  ]) async {
    await farMenu(context, s, kind, id, lane: lane, title: title);
    if (mounted) _again();
  }

  Future<void> _new() async {
    await newOnDesktop(context, s);
    if (mounted) _again();
  }

  @override
  Widget build(BuildContext context) => Loader(
    key: ValueKey(_n == 0),
    every: const Duration(seconds: 4),
    load: () async => await s.far.ask('tree') as Json,
    builder: (context, v, again) {
      final pinned = rows(v['pinned']), l = rows(v['list']);
      final spaces = [
        ...pinned,
        for (final e in l)
          if (e['workspace'] is Json)
            e['workspace'] as Json
          else
            ...rows(e['workspaces']),
      ];
      return DeskPage(
        title: 'Workspaces',
        subtitle: '${spaces.length} on ${s.name}',
        onRefresh: again,
        actions: [
          IconBtn(
            LucideIcons.plus,
            label: 'New',
            size: 22,
            color: context.tones.text,
            onTap: _new,
          ),
        ],
        children: [
          if (pinned.isNotEmpty) ...[
            const SectionTitle('Pinned'),
            for (final w in pinned) _space(w, spaces),
            if (l.isNotEmpty) const SectionTitle('All'),
          ],
          for (final e in l)
            if (e['workspace'] is Json)
              _space(e['workspace'] as Json, spaces)
            else
              ..._folder(e, spaces),
          if (spaces.isEmpty)
            Blank(
              icon: LucideIcons.layoutGrid,
              title: 'No workspace yet',
              action: FilledButton(
                onPressed: () => _do('new', ['workspace']),
                child: const Text('New workspace'),
              ),
            ),
        ],
      );
    },
  );

  List<Widget> _folder(Json e, List<Json> all) {
    final t = context.tones, f = e['folder'] as Json, id = '${f['id']}';
    final l = rows(e['workspaces']), shut = _shut.contains(id);
    final ink = paint(f['color']) ?? t.muted;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 14, 16, 8),
        child: Tap(
          onTap: () => setState(() => shut ? _shut.remove(id) : _shut.add(id)),
          onLongPress: () => _menu('folder', id, '${f['label'] ?? 'Folder'}'),
          child: Row(
            children: [
              Icon(
                shut ? LucideIcons.folder : LucideIcons.folderOpen,
                size: 18,
                color: ink,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  '${f['label'] ?? 'Folder'}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text('${l.length}', style: TextStyle(color: t.dim)),
              IconBtn(
                LucideIcons.ellipsis,
                label: 'More',
                box: 36,
                onTap: () => _menu('folder', id, '${f['label'] ?? 'Folder'}'),
              ),
            ],
          ),
        ),
      ),
      if (!shut)
        for (final w in l) _space(w, all),
    ];
  }

  Widget _space(Json w, List<Json> all) {
    final t = context.tones, id = '${w['id']}';
    final groups = rows(w['groups']);
    final tabs = [for (final g in groups) ...rows(g['tabs'])];
    final open =
        _open.contains(id) || (w['on'] == true && !_open.contains('-$id'));
    final ink = paint(w['color']) ?? (w['on'] == true ? t.accent : t.muted);
    void more() => _menu('workspace', id, '${w['label']}');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Group(
        children: [
          InkWell(
            onTap: () => setState(() {
              _open.remove(open ? id : '-$id');
              _open.add(open ? '-$id' : id);
            }),
            onLongPress: more,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
              child: Row(
                children: [
                  SizedBox(
                    width: 26,
                    child: Icon(
                      sign(w['icon']) ?? LucideIcons.layoutGrid,
                      size: 21,
                      color: ink,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${w['label']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  letterSpacing: -0.1,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (w['on'] == true) ...[
                              const SizedBox(width: 8),
                              Tag('Open', color: t.accent),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if ('${w['cwd'] ?? ''}'.isNotEmpty)
                              base('${w['cwd']}'),
                            tabs.length == 1 ? '1 tab' : '${tabs.length} tabs',
                          ].join('  ·  '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: t.dim),
                        ),
                      ],
                    ),
                  ),
                  IconBtn(LucideIcons.ellipsis, label: 'More', onTap: more),
                ],
              ),
            ),
          ),
          if (open) ...[
            for (final g in groups) ...[
              if (groups.length > 1)
                _GroupHead(
                  at: groups.indexOf(g) + 1,
                  onMore: () => _menu('group', '${g['id']}', 'Group'),
                ),
              for (final tab in rows(g['tabs'])) _tab(w, tab, all),
            ],
            Row(
              children: [
                for (final (icon, label, act) in [
                  (LucideIcons.squareTerminal, 'Terminal', 'terminal'),
                  (LucideIcons.globe, 'Browser', 'web'),
                  (LucideIcons.monitor, 'Show there', ''),
                ])
                  Expanded(
                    child: InkWell(
                      onTap: () async {
                        if (act.isEmpty) {
                          await _do('go', [id]);
                          return;
                        }
                        await s.far.ask('go', [id]);
                        await _do('new', [act]);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, size: 16, color: t.muted),
                            const SizedBox(width: 7),
                            Text(
                              label,
                              style: TextStyle(fontSize: 13, color: t.muted),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _tab(Json w, Json tab, List<Json> all) {
    final t = context.tones, kind = '${tab['kind']}';
    final web = tab['web'] is Json ? tab['web'] as Json : tab;
    return Line(
      leading: Icon(
        kindSign(kind),
        size: 18,
        color: paint(tab['color']) ?? t.muted,
      ),
      title: '${tab['label']}',
      subtitle: kind == 'web' ? web['url'] as String? : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tab['locked'] == true)
            Icon(LucideIcons.lock, size: 14, color: t.dim),
          if (tab['floats'] == true) ...[
            const SizedBox(width: 6),
            Icon(LucideIcons.pictureInPicture2, size: 14, color: t.dim),
          ],
          if (tab['on'] == true) ...[
            const SizedBox(width: 9),
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: t.accent,
                shape: BoxShape.circle,
              ),
            ),
          ],
          IconBtn(
            LucideIcons.ellipsis,
            label: 'More',
            box: 34,
            size: 18,
            onTap: () => _tabMore(w, tab, all),
          ),
        ],
      ),
      onTap: () => openTab(context, s, w, tab),
      onLongPress: () => _tabMore(w, tab, all),
    );
  }

  Future<void> _tabMore(Json w, Json tab, List<Json> all) async {
    final id = '${tab['id']}', label = '${tab['label']}';
    await showActions(context, label, [
      (
        LucideIcons.monitor,
        'Look at it in the live window',
        () async {
          await attempt(context, () => s.far.ask('go', [w['id'], id]));
          if (mounted) {
            await push(context, LiveScreen(session: s, tab: id, title: label));
          }
        },
      ),
      if (all.length > 1)
        (
          LucideIcons.folderInput,
          'Move to another workspace',
          () async {
            final to = await showSheet<String>(
              context,
              (c) => ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                children: [
                  const SheetHead('Move to'),
                  Tiles(
                    children: [
                      for (final o in all)
                        if (o['id'] != w['id'])
                          ChoiceTile(
                            title: '${o['label']}',
                            subtitle: '${o['cwd'] ?? ''}',
                            onTap: () => Navigator.pop(c, '${o['id']}'),
                          ),
                    ],
                  ),
                ],
              ),
            );
            if (to != null) await _do('move', ['tab', id, to]);
          },
        ),
      (
        LucideIcons.ellipsis,
        'All of the desktop’s menu',
        () => _menu('tab', id, label),
      ),
    ]);
  }
}

class _GroupHead extends StatelessWidget {
  const _GroupHead({required this.at, required this.onMore});
  final int at;
  final VoidCallback onMore;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 6, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Group $at',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: t.dim,
              ),
            ),
          ),
          IconBtn(LucideIcons.ellipsis, label: 'More', box: 34, onTap: onMore),
        ],
      ),
    );
  }
}
