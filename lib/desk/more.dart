import 'dart:convert';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'files.dart';
import 'git.dart' show openLink;
import 'kit.dart';
import 'options.dart' show LineSheet;
import 'spaces.dart' show does;

/// What the desktop's agents know to do.
class SkillsScreen extends StatelessWidget {
  const SkillsScreen({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) => Loader(
    load: () async => rows(await session.far.run('skills:list')),
    builder: (context, l, again) => DeskPage(
      title: 'Skills',
      subtitle: 'On ${session.name}',
      onRefresh: again,
      children: [
        if (l.isEmpty)
          const Blank(title: 'No skill yet')
        else
          Group(
            children: [
              for (final k in l)
                Line(
                  icon: k['bundled'] == true
                      ? LucideIcons.package
                      : LucideIcons.sparkles,
                  title: '${k['name']}',
                  subtitle: [
                    if (k['conflict'] == true) 'Not all copies are alike',
                    '${k['description']}',
                  ].join('. '),
                  trailing: Switch(
                    value: k['enabled'] == true,
                    onChanged: (v) async {
                      await attempt(
                        context,
                        () =>
                            session.far.run('skills:set-enabled', [k['id'], v]),
                      );
                      await again();
                    },
                  ),
                  onTap: () => showActions(context, '${k['name']}', [
                    if ('${k['skillFile']}'.isNotEmpty)
                      (
                        LucideIcons.bookOpen,
                        'Read it',
                        () =>
                            openHostFile(context, session, '${k['skillFile']}'),
                      ),
                    for (final p in '${k['path']}'.split('\n'))
                      if (p.isNotEmpty)
                        (
                          LucideIcons.folder,
                          'Files in ${base(up(p) ?? p) == 'skills' ? base(up(up(p) ?? p) ?? p) : base(p)}',
                          () => push(
                            context,
                            FolderScreen(session: session, path: p),
                          ),
                        ),
                  ]),
                ),
            ],
          ),
      ],
    ),
  );
}

/// Commands kept for the terminals.
class SnippetsScreen extends StatelessWidget {
  const SnippetsScreen({super.key, required this.session});
  final Session session;

  Future<void> _edit(
    BuildContext context,
    List<Json> l,
    Future<void> Function() again, [
    int? at,
  ]) async {
    final v = await showSheet<Json>(
      context,
      (_) => _Snippet(at == null ? const {} : l[at]),
    );
    if (v == null || !context.mounted) return;
    final now = [...l];
    at == null ? now.add(v) : now[at] = v;
    await attempt(context, () => session.far.ask('snippets', [now]));
    await again();
  }

  @override
  Widget build(BuildContext context) => Loader(
    load: () async => rows(await session.far.ask('snippets')),
    builder: (context, l, again) => DeskPage(
      title: 'Snippets',
      subtitle: 'A tap puts one into the open terminal',
      onRefresh: again,
      actions: [
        IconBtn(
          LucideIcons.plus,
          label: 'New snippet',
          size: 22,
          color: context.tones.text,
          onTap: () => _edit(context, l, again),
        ),
      ],
      children: [
        if (l.isEmpty)
          Blank(
            title: 'No snippet yet',
            text: 'Keep the commands you type often.',
            action: FilledButton(
              onPressed: () => _edit(context, l, again),
              child: const Text('New snippet'),
            ),
          )
        else
          Group(
            children: [
              for (final (i, v) in l.indexed)
                Line(
                  title: '${v['name']}',
                  code: true,
                  subtitle: v['cmd'] == v['name'] ? null : '${v['cmd']}',
                  trailing: IconBtn(
                    LucideIcons.play,
                    label: 'Run',
                    size: 18,
                    color: context.tones.good,
                    onTap: () => _put(context, v, true),
                  ),
                  onTap: () => showActions(
                    context,
                    '${v['name']}',
                    [
                      (
                        LucideIcons.play,
                        'Run in the open terminal',
                        () => _put(context, v, true),
                      ),
                      (
                        LucideIcons.textCursorInput,
                        'Only type it there',
                        () => _put(context, v, false),
                      ),
                      (
                        LucideIcons.copy,
                        'Copy',
                        () => copy(context, '${v['cmd']}'),
                      ),
                      (
                        LucideIcons.pencilLine,
                        'Edit',
                        () => _edit(context, l, again, i),
                      ),
                      (
                        LucideIcons.trash2,
                        'Delete',
                        () async {
                          await attempt(
                            context,
                            () => session.far.ask('snippets', [
                              [...l]..removeAt(i),
                            ]),
                          );
                          await again();
                        },
                      ),
                    ],
                    danger: const {'Delete'},
                  ),
                ),
            ],
          ),
      ],
    ),
  );

  Future<void> _put(BuildContext context, Json v, bool run) async {
    Future<void> put([String to = '', String name = 'the open terminal']) =>
        attempt(context, () async {
          await session.far.ask('snippet', [to, v['cmd'], run]);
          if (!context.mounted) return;
          say(context, run ? 'It runs in $name' : 'Typed into $name');
        });
    final l = await attempt(context, () async {
      final tree = await session.far.ask('tree') as Json, l = <Act>[];
      var open = false;
      for (final w in spacesIn(tree)) {
        for (final g in rows(w['groups'])) {
          for (final x in rows(g['tabs']).where((x) => x['kind'] == 'term')) {
            open |= w['id'] == tree['active'] && w['active'] == x['id'];
            l.add((
              LucideIcons.squareTerminal,
              '${w['label']}, ${x['label']}',
              () => put('${x['id']}', '${x['label']}'),
            ));
          }
        }
      }
      return open ? const <Act>[] : l;
    });
    if (l == null || !context.mounted) return;
    // A chat or a page is in front there: which terminal is meant?
    return l.isEmpty ? put() : showActions(context, 'In which terminal?', l);
  }
}

class _Snippet extends StatefulWidget {
  const _Snippet(this.v);
  final Json v;
  @override
  State<_Snippet> createState() => _SnippetState();
}

class _SnippetState extends State<_Snippet> {
  late final _name = TextEditingController(text: '${widget.v['name'] ?? ''}');
  late final _cmd = TextEditingController(text: '${widget.v['cmd'] ?? ''}');
  @override
  void dispose() {
    _name.dispose();
    _cmd.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
    children: [
      Text(
        widget.v.isEmpty ? 'New snippet' : 'Edit snippet',
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _name,
        autofocus: widget.v.isEmpty,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(hintText: 'Name'),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _cmd,
        autocorrect: false,
        minLines: 2,
        maxLines: 6,
        style: mono.copyWith(fontSize: 14),
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(hintText: 'npm run dev'),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _name.text.trim().isEmpty || _cmd.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, <String, dynamic>{
                'name': _name.text.trim(),
                'cmd': _cmd.text.trimRight(),
              }),
        child: const Text('Save'),
      ),
    ],
  );
}

/// The machines the desktop reaches over SSH.
class HostsScreen extends StatefulWidget {
  const HostsScreen({super.key, required this.session});
  final Session session;
  @override
  State<HostsScreen> createState() => _HostsScreenState();
}

class _HostsScreenState extends State<HostsScreen> {
  final _tests = <String, Json?>{};
  Session get s => widget.session;

  Future<void> _edit(Future<void> Function() again, [Json h = const {}]) async {
    final v = await showSheet<Json>(context, (_) => _Host(h));
    if (v == null || !mounted) return;
    final e = await attempt(
      context,
      () async =>
          (await s.far.run('ssh:save-host', [v, '${h['name'] ?? ''}']),),
    );
    if (e?.$1 is String && mounted) say(context, '${e!.$1}');
    await again();
  }

  Future<void> _test(String name) async {
    setState(() => _tests[name] = null);
    final v = await attempt(
      context,
      () async => await s.far.run('ssh:test-host', [name]) as Json,
    );
    if (mounted) {
      setState(() => v == null ? _tests.remove(name) : _tests[name] = v);
    }
  }

  @override
  Widget build(BuildContext context) => Loader(
    load: () async => rows(await s.far.run('ssh:hosts')),
    builder: (context, l, again) {
      final t = context.tones;
      return DeskPage(
        title: 'SSH hosts',
        subtitle: 'From ${s.name}’s ~/.ssh/config',
        onRefresh: again,
        actions: [
          IconBtn(
            LucideIcons.plus,
            label: 'New host',
            size: 22,
            color: t.text,
            onTap: () => _edit(again),
          ),
        ],
        children: [
          if (l.isEmpty)
            Blank(
              title: 'No host yet',
              text: 'A new terminal can start on any of them.',
              action: FilledButton(
                onPressed: () => _edit(again),
                child: const Text('New host'),
              ),
            )
          else
            Group(
              children: [
                for (final h in l)
                  () {
                    final name = '${h['name']}', r = _tests[name];
                    final to = [
                      if ('${h['user'] ?? ''}'.isNotEmpty) '${h['user']}@',
                      '${h['hostName'] ?? name}',
                      if ('${h['port'] ?? ''}'.isNotEmpty) ':${h['port']}',
                    ].join();
                    return Line(
                      icon: LucideIcons.server,
                      title: name,
                      subtitle: r == null ? to : '$to\n${r['message']}',
                      trailing: _tests.containsKey(name) && r == null
                          ? const Pulse()
                          : r == null
                          ? const SizedBox()
                          : Icon(
                              r['ok'] == true
                                  ? LucideIcons.circleCheck
                                  : LucideIcons.circleX,
                              size: 18,
                              color: r['ok'] == true ? t.good : t.bad,
                            ),
                      onTap: () => showActions(
                        context,
                        name,
                        [
                          (LucideIcons.plugZap, 'Test', () => _test(name)),
                          if (h['editable'] == true) ...[
                            (
                              LucideIcons.pencilLine,
                              'Edit',
                              () => _edit(again, h),
                            ),
                            (
                              LucideIcons.trash2,
                              'Remove',
                              () async {
                                if (!await confirm(
                                      context,
                                      title: 'Remove $name?',
                                      text: 'It is taken out of the desktop’s ~/.ssh/config.',
                                      action: 'Remove',
                                      danger: true,
                                    ) ||
                                    !context.mounted) {
                                  return;
                                }
                                await attempt(
                                  context,
                                  () => s.far.run('ssh:remove-host', [name]),
                                );
                                await again();
                              },
                            ),
                          ],
                        ],
                        danger: const {'Remove'},
                      ),
                    );
                  }(),
              ],
            ),
        ],
      );
    },
  );
}

class _Host extends StatefulWidget {
  const _Host(this.h);
  final Json h;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late final _name = TextEditingController(text: '${widget.h['name'] ?? ''}');
  late final _host = TextEditingController(
    text: [
      if ('${widget.h['user'] ?? ''}'.isNotEmpty) '${widget.h['user']}@',
      '${widget.h['hostName'] ?? ''}',
    ].join(),
  );
  late final _port = TextEditingController(text: '${widget.h['port'] ?? ''}');
  @override
  void dispose() {
    for (final c in [_name, _host, _port]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
    children: [
      Text(
        widget.h.isEmpty ? 'New host' : 'Edit host',
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 16),
      for (final (c, hint, keys) in [
        (_name, 'Name', TextInputType.text),
        (_host, 'me@example.com', TextInputType.url),
        (_port, 'Port (22)', TextInputType.number),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: c,
            autocorrect: false,
            keyboardType: keys,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(hintText: hint),
          ),
        ),
      const SizedBox(height: 6),
      FilledButton(
        onPressed: _name.text.trim().isEmpty || _host.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, <String, dynamic>{
                'name': _name.text.trim(),
                'host': _host.text.trim(),
                'port': _port.text.trim(),
              }),
        child: const Text('Save'),
      ),
    ],
  );
}

/// The desktop's profiles: each with workspaces, chats and settings of its own.
class ProfilesScreen extends StatelessWidget {
  const ProfilesScreen({super.key, required this.session});
  final Session session;
  Session get s => session;

  @override
  Widget build(BuildContext context) => Loader(
    load: () async => await s.far.run('profiles:list') as Json,
    builder: (context, v, again) {
      final t = context.tones, l = rows(v['profiles']);
      Future<void> run(String what, Object? a) async {
        await attempt(context, () => s.far.run(what, [a]));
        await again();
      }

      return DeskPage(
        title: 'Profiles',
        subtitle: 'Each has its own workspaces, chats and settings',
        onRefresh: again,
        actions: [
          IconBtn(
            LucideIcons.plus,
            label: 'New profile',
            size: 22,
            color: t.text,
            onTap: () async {
              final n = await askText(
                context,
                title: 'New profile',
                hint: 'Work',
                action: 'Create',
              );
              if (n != null) await run('profiles:create', {'name': n});
            },
          ),
        ],
        children: [
          Group(
            children: [
              for (final p in l)
                Line(
                  leading: _Face(p),
                  title: '${p['name']}',
                  subtitle: [
                    if (p['id'] == v['active']) 'Open now',
                    if (p['id'] == v['default']) 'Opens at the start',
                  ].join('  ·  '),
                  check: p['id'] == v['active'],
                  trailing: const SizedBox(),
                  onTap: () => showActions(
                    context,
                    '${p['name']}',
                    [
                      if (p['id'] != v['active'])
                        (
                          LucideIcons.arrowRightLeft,
                          'Switch the desktop to it',
                          () async {
                            await does(context, s, 'profile', [p['id']]);
                            s.desktop.refresh();
                            await again();
                          },
                        ),
                      if (p['id'] != v['default'])
                        (
                          LucideIcons.star,
                          'Open it at the start',
                          () => run('profiles:setDefault', p['id']),
                        ),
                      (
                        LucideIcons.pencilLine,
                        'Rename',
                        () async {
                          final n = await askText(
                            context,
                            title: 'Rename profile',
                            value: '${p['name']}',
                          );
                          if (n != null) {
                            await run('profiles:update', {
                              'id': p['id'],
                              'name': n,
                            });
                          }
                        },
                      ),
                      (
                        LucideIcons.image,
                        'Choose a picture',
                        () async {
                          final f = await attempt(
                            context,
                            () => ImagePicker().pickImage(
                              source: ImageSource.gallery,
                              maxWidth: 256,
                              maxHeight: 256,
                            ),
                          );
                          if (f == null) return;
                          final b = await f.readAsBytes();
                          final png = b.length > 3 && b[0] == 0x89;
                          await run('profiles:update', {
                            'id': p['id'],
                            'avatar':
                                'data:image/${png ? 'png' : 'jpeg'};base64,${base64Encode(b)}',
                          });
                        },
                      ),
                      if ('${p['avatar'] ?? ''}'.isNotEmpty)
                        (
                          LucideIcons.imageOff,
                          'Remove the picture',
                          () => run('profiles:update', {
                            'id': p['id'],
                            'avatar': '',
                          }),
                        ),
                      if (l.length > 1)
                        (
                          LucideIcons.trash2,
                          'Delete',
                          () async {
                            if (!await confirm(
                                  context,
                                  title: 'Delete “${p['name']}”?',
                                  text: 'Its workspaces and settings are deleted on the desktop. This can’t be undone.',
                                  action: 'Delete',
                                  danger: true,
                                ) ||
                                !context.mounted) {
                              return;
                            }
                            await attempt(
                              context,
                              () => s.far.ask('profile', [p['id'], 'delete']),
                            );
                            await again();
                          },
                        ),
                    ],
                    danger: const {'Delete'},
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );
}

class _Face extends StatelessWidget {
  const _Face(this.p);
  final Json p;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, a = '${p['avatar'] ?? ''}', i = a.indexOf(',');
    final name = '${p['name']}';
    return ClipPath(
      clipper: ShapeBorderClipper(shape: squircle(8)),
      child: Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        color: t.accent.withValues(alpha: 0.2),
        child: a.startsWith('data:') && i > 0
            ? Image.memory(
                base64Decode(a.substring(i + 1)),
                width: 22,
                height: 22,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox(),
              )
            : Text(
                name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: t.accent,
                ),
              ),
      ),
    );
  }
}

/// Where the desktop's browser has been.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.session});
  final Session session;
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _find = TextEditingController();
  Session get s => widget.session;
  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Loader(
    load: () async => rows(await s.far.ask('history')),
    builder: (context, all, again) {
      final t = context.tones, q = _find.text.toLowerCase();
      final l = [
        for (final h in all)
          if ('${h['title']} ${h['url']}'.toLowerCase().contains(q)) h,
      ];
      return DeskPage(
        title: 'Browser history',
        subtitle: 'On ${s.name}',
        onRefresh: again,
        actions: [
          if (all.isNotEmpty)
            IconBtn(
              LucideIcons.trash2,
              label: 'Clear',
              color: t.text,
              onTap: () async {
                if (!await confirm(
                      context,
                      title: 'Clear the history?',
                      text: 'All ${all.length} pages are forgotten.',
                      action: 'Clear',
                      danger: true,
                    ) ||
                    !context.mounted) {
                  return;
                }
                await attempt(context, () => s.far.ask('history', ['clear']));
                await again();
              },
            ),
        ],
        children: [
          if (all.length > 7)
            SearchField(
              controller: _find,
              hint: 'Find a page',
              onChanged: (_) => setState(() {}),
            ),
          if (l.isEmpty)
            Blank(title: all.isEmpty ? 'No page yet' : 'None like that')
          else
            Group(
              children: [
                for (final h in l.take(300))
                  Line(
                    icon: LucideIcons.globe,
                    title: '${h['title'] ?? ''}'.isEmpty
                        ? '${h['url']}'
                        : '${h['title']}',
                    subtitle: '${h['url']}',
                    onTap: () => showActions(
                      context,
                      '${h['title'] ?? h['url']}',
                      [
                        (
                          LucideIcons.monitor,
                          'Open in the desktop’s browser',
                          () => does(context, s, 'new', ['web', '', h['url']]),
                        ),
                        (
                          LucideIcons.squareArrowOutUpRight,
                          'Open on this phone',
                          () => openLink(context, '${h['url']}'),
                        ),
                        (
                          LucideIcons.copy,
                          'Copy address',
                          () => copy(context, '${h['url']}'),
                        ),
                        (
                          LucideIcons.trash2,
                          'Forget it',
                          () async {
                            await attempt(
                              context,
                              () => s.far.ask('history', [
                                {'remove': h['url']},
                              ]),
                            );
                            await again();
                          },
                        ),
                      ],
                      danger: const {'Forget it'},
                    ),
                  ),
              ],
            ),
        ],
      );
    },
  );
}

/// Secrets the desktop's agents ask for: they get them as variables, and never see them.
class SecretsScreen extends StatelessWidget {
  const SecretsScreen({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) => Loader(
    every: const Duration(seconds: 3),
    load: () async => rows(await session.far.ask('secrets')),
    builder: (context, l, again) => DeskPage(
      title: 'Secrets',
      subtitle: 'What agents ask for',
      children: [
        if (l.isEmpty)
          const Blank(
            title: 'Nothing is asked for',
            text: 'When an agent on the desktop needs a password or key, it can be given here. The agent gets the name of a variable, not the value.',
          )
        else
          Group(
            children: [
              for (final q in l)
                Line(
                  icon: LucideIcons.keyRound,
                  title: '${q['name']}',
                  subtitle: '${q['from']}: ${q['reason']}',
                  chevron: true,
                  onTap: () async {
                    await giveSecret(context, session, q);
                    await again();
                  },
                ),
            ],
          ),
      ],
    ),
  );
}

Future<void> giveSecret(BuildContext context, Session s, Json q) async {
  final v = await showSheet<String>(
    context,
    (_) => LineSheet(
      title: '${q['name']}',
      value: '',
      hint: 'Value',
      note:
          '${q['from']} asks: ${q['reason']}\nIt goes to the agent’s program only and is kept nowhere.',
      secret: true,
    ),
  );
  if (!context.mounted) return;
  if (v == null || v.isEmpty) {
    if (await confirm(
          context,
          title: 'Refuse it?',
          text: 'The agent is told that it won’t get it.',
          action: 'Refuse',
          danger: true,
        ) &&
        context.mounted) {
      await attempt(context, () => s.far.ask('secret', [q['id'], false]));
    }
    return;
  }
  await attempt(
    context,
    () => s.far.ask('secret', [q['id'], true, q['name'], v]),
  );
}
