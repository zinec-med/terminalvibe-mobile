import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screens/terminal.dart';
import '../src/rust/api/types.dart' show TerminalRow;
import 'git.dart' show openLink;
import 'kit.dart';
import 'options.dart' show LineSheet;
import 'page.dart';

/// The coding agents of the desktop: what is installed, how each is started, signing in, updates.
class AgentsScreen extends StatefulWidget {
  const AgentsScreen({super.key, required this.session});
  final Session session;
  @override
  State<AgentsScreen> createState() => _AgentsScreenState();
}

class _AgentsScreenState extends State<AgentsScreen> {
  Map<String, Json> _new = const {};
  bool _looking = false;
  String? _busy;
  Session get s => widget.session;

  Future<void> _check() async {
    setState(() => _looking = true);
    final v = await attempt(
      context,
      () => s.far.run('providers:check-updates'),
    );
    if (!mounted) return;
    setState(() {
      _looking = false;
      _new = {for (final x in rows(v)) '${x['id']}': x};
    });
    if (v != null && !_new.values.any((x) => x['status'] == 'available')) {
      say(context, 'All agents are up to date');
    }
  }

  Future<void> _update(String id, Future<void> Function() again) async {
    setState(() => _busy = id);
    final v = await attempt(
      context,
      () => s.far.run('providers:update-agent', [id]),
    );
    if (!mounted) return;
    setState(() => (_busy = null, _new = {..._new}..remove(id)));
    if (v is Json) say(context, '${v['error'] ?? 'Updated'}');
    await again();
  }

  @override
  Widget build(BuildContext context) => Loader(
    load: () async => rows(await s.far.ask('providers')),
    builder: (context, l, again) {
      final t = context.tones;
      Widget line(Json p) {
        final id = '${p['id']}', up = _new[id];
        final there = p['installed'] == true;
        return Line(
          leading: AgentIcon('${p['bin']}', size: 21),
          title: '${p['name']}',
          subtitle: [
            if (there) '${p['version'] ?? 'Installed'}' else 'Not installed',
            if (there && p['enabled'] == false) 'Off',
            if (up?['status'] == 'available') '${up!['latest']} is there',
          ].join('  ·  '),
          chevron: true,
          trailing: _busy == id
              ? const Pulse()
              : up?['status'] == 'available'
              ? Tap(
                  onTap: () => _update(id, again),
                  child: Tag('Update', color: t.accent),
                )
              : null,
          onTap: () async {
            await push(context, AgentScreen(session: s, id: id));
            await again();
          },
        );
      }

      final own = [
        for (final p in l)
          if (p['installed'] == true) p,
      ];
      final rest = [
        for (final p in l)
          if (p['installed'] != true) p,
      ];
      return DeskPage(
        title: 'Agents',
        subtitle: 'On ${s.name}',
        onRefresh: again,
        actions: [
          IconBtn(
            LucideIcons.plus,
            label: 'Add an agent',
            size: 22,
            color: t.text,
            onTap: () async {
              await push(context, AddAgentScreen(session: s, have: l));
              await again();
            },
          ),
        ],
        children: [
          if (own.isNotEmpty) ...[
            SectionTitle(
              'Installed',
              trailing: _looking
                  ? const Pulse()
                  : Tap(
                      onTap: _check,
                      child: Text(
                        'Look for updates',
                        style: TextStyle(fontSize: 13.5, color: t.accent),
                      ),
                    ),
            ),
            Group(children: [for (final p in own) line(p)]),
          ],
          if (rest.isNotEmpty) ...[
            const SectionTitle('Not installed'),
            Group(children: [for (final p in rest) line(p)]),
          ],
        ],
      );
    },
  );
}

/// One agent: on or off, its program, folder, arguments and environment.
class AgentScreen extends StatefulWidget {
  const AgentScreen({super.key, required this.session, required this.id});
  final Session session;
  final String id;
  @override
  State<AgentScreen> createState() => _AgentScreenState();
}

class _AgentScreenState extends State<AgentScreen> {
  Session get s => widget.session;

  Future<void> _set(Json change, Future<void> Function() again) async {
    await attempt(context, () => s.far.ask('provider', [widget.id, change]));
    await again();
  }

  Future<String?> _line(String title, String value, String hint) =>
      showSheet<String>(
        context,
        (_) => LineSheet(title: title, value: value, hint: hint),
      );

  /// The agent's arguments as one line: quotes keep words together.
  static List<String> split(String line) => [
    for (final m in RegExp(r'''"([^"]*)"|'([^']*)'|(\S+)''').allMatches(line))
      m[1] ?? m[2] ?? m[3]!,
  ];
  static String join(List<String> l) =>
      l.map((a) => a.isEmpty || a.contains(' ') ? '"$a"' : a).join(' ');

  @override
  Widget build(BuildContext context) => Loader(
    load: () async =>
        rows(await s.far.ask('providers'))
            .where((p) => p['id'] == widget.id)
            .firstOrNull ??
        <String, dynamic>{},
    builder: (context, p, again) {
      final t = context.tones;
      if (p.isEmpty) {
        return const DeskPage(
          title: 'Agent',
          children: [Blank(icon: LucideIcons.bot, title: 'It is gone')],
        );
      }
      final args = words(p['args']), env = rows(p['env']);
      // Values that are secret aren't told; they stay as they are unless a new one is given.
      Json kept(Json e) => {
        'name': e['name'],
        'secret': e['secret'],
        if (e['secret'] != true) 'value': e['value'],
      };
      return DeskPage(
        title: '${p['name']}',
        subtitle: p['installed'] == true
            ? '${p['version'] ?? 'Installed'}'
            : 'Not installed',
        onRefresh: again,
        children: [
          const SizedBox(height: 6),
          Group(
            children: [
              Line(
                title: 'Use this agent',
                subtitle: 'Offered in chats on the desktop and here',
                trailing: Switch(
                  value: p['enabled'] == true,
                  onChanged: p['installed'] == true
                      ? (v) => _set({'enabled': v}, again)
                      : null,
                ),
              ),
              if (p['login'] == true && p['installed'] == true)
                Line(
                  icon: LucideIcons.logIn,
                  title: 'Sign in',
                  chevron: true,
                  onTap: () => signIn(
                    context,
                    s,
                    widget.id,
                    bin: '${p['customBin'] ?? p['bin']}',
                    own: '${p['source']}'.isEmpty,
                  ),
                ),
            ],
          ),
          const SectionTitle('How it is started'),
          Group(
            children: [
              Line(
                title: 'Program',
                subtitle: '${p['customBin'] ?? p['path'] ?? p['bin']}',
                chevron: true,
                onTap: () async {
                  final v = await _line(
                    'Program',
                    '${p['customBin'] ?? ''}',
                    '${p['path'] ?? '/usr/local/bin/${p['bin']}'}',
                  );
                  if (v != null) await _set({'bin': v}, again);
                },
              ),
              if (p['folder'] != null)
                Line(
                  title: 'Its folder',
                  subtitle: '${p['configDir'] ?? p['folder']}',
                  chevron: true,
                  onTap: () async {
                    final v = await _line(
                      'Its folder',
                      '${p['configDir'] ?? ''}',
                      '${p['folder']}',
                    );
                    if (v != null) await _set({'configDir': v}, again);
                  },
                ),
              Line(
                title: 'Arguments',
                subtitle: args.isEmpty ? 'None' : join(args),
                chevron: true,
                onTap: () async {
                  final v = await _line(
                    'Arguments',
                    join(args),
                    '--flag value',
                  );
                  if (v != null) await _set({'args': split(v)}, again);
                },
              ),
            ],
          ),
          SectionTitle(
            'Environment',
            trailing: Tap(
              onTap: () async {
                final v = await showSheet<Json>(context, (_) => const _Var());
                if (v == null) return;
                await _set({
                  'env': [
                    for (final e in env)
                      if (e['name'] != v['name']) kept(e),
                    v,
                  ],
                }, again);
              },
              child: Text(
                'Add',
                style: TextStyle(fontSize: 13.5, color: t.accent),
              ),
            ),
          ),
          if (env.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: Text(
                'No variables of its own',
                style: TextStyle(color: t.dim),
              ),
            )
          else
            Group(
              children: [
                for (final e in env)
                  Line(
                    icon: e['secret'] == true
                        ? LucideIcons.keyRound
                        : LucideIcons.variable,
                    title: '${e['name']}',
                    subtitle: e['secret'] == true
                        ? 'Secret'
                        : '${e['value'] ?? ''}',
                    trailing: IconBtn(
                      LucideIcons.x,
                      label: 'Remove',
                      box: 34,
                      size: 17,
                      onTap: () => _set({
                        'env': [
                          for (final o in env)
                            if (o != e) kept(o),
                        ],
                      }, again),
                    ),
                    onTap: () async {
                      final v = await showSheet<Json>(
                        context,
                        (_) => _Var(
                          name: '${e['name']}',
                          secret: e['secret'] == true,
                        ),
                      );
                      if (v == null) return;
                      await _set({
                        'env': [
                          for (final o in env)
                            if (o == e) v else kept(o),
                        ],
                      }, again);
                    },
                  ),
              ],
            ),
          if ('${p['source']}'.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
              child: Group(
                margin: EdgeInsets.zero,
                children: [
                  Line(
                    icon: LucideIcons.trash2,
                    title: 'Remove this agent',
                    danger: true,
                    onTap: () async {
                      if (!await confirm(
                            context,
                            title: 'Remove ${p['name']}?',
                            text: 'Its chats stay. It can be added again.',
                            action: 'Remove',
                            danger: true,
                          ) ||
                          !context.mounted) {
                        return;
                      }
                      final v = await attempt(
                        context,
                        () => s.far.ask('provider', [
                          widget.id,
                          {'remove': true},
                        ]),
                      );
                      if (v != null && context.mounted) Navigator.pop(context);
                    },
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _Var extends StatefulWidget {
  const _Var({this.name = '', this.secret = false});
  final String name;
  final bool secret;
  @override
  State<_Var> createState() => _VarState();
}

class _VarState extends State<_Var> {
  late final _name = TextEditingController(text: widget.name);
  final _value = TextEditingController();
  late bool _secret = widget.secret;
  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
    children: [
      const Text(
        'Variable',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _name,
        autofocus: widget.name.isEmpty,
        autocorrect: false,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(hintText: 'API_KEY'),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _value,
        autocorrect: false,
        obscureText: _secret,
        decoration: const InputDecoration(hintText: 'Value'),
      ),
      const SizedBox(height: 6),
      Line(
        inset: 4,
        title: 'Keep it secret',
        subtitle: 'Not shown again, here or there',
        trailing: Switch(
          value: _secret,
          onChanged: (v) => setState(() => _secret = v),
        ),
      ),
      const SizedBox(height: 10),
      FilledButton(
        onPressed: _name.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, <String, dynamic>{
                'name': _name.text.trim(),
                'value': _value.text,
                'secret': _secret,
              }),
        child: const Text('Save'),
      ),
    ],
  );
}

/// Signing in goes on at the desktop: with a page and a code here, in its own browser, or in a terminal.
Future<void> signIn(
  BuildContext context,
  Session s,
  String id, {
  required String bin,
  required bool own,
}) async {
  final quick = own && (id == 'claude' || id == 'codex');
  final how = !quick
      ? 'terminal'
      : await showSheet<String>(
          context,
          (c) => ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            children: [
              const SheetHead('Sign in'),
              Tiles(
                children: [
                  if (id == 'claude')
                    ChoiceTile(
                      leading: const Icon(LucideIcons.smartphone, size: 20),
                      title: 'On this phone',
                      subtitle: 'Then paste the code it shows',
                      onTap: () => Navigator.pop(c, 'here'),
                    ),
                  ChoiceTile(
                    leading: const Icon(LucideIcons.monitor, size: 20),
                    title: 'In the desktop’s browser',
                    subtitle: 'Seen and touched from here',
                    onTap: () => Navigator.pop(c, 'there'),
                  ),
                  ChoiceTile(
                    leading: const Icon(LucideIcons.squareTerminal, size: 20),
                    title: 'In a terminal',
                    subtitle: 'As the agent’s own program asks',
                    onTap: () => Navigator.pop(c, 'terminal'),
                  ),
                ],
              ),
            ],
          ),
        );
  if (how == null || !context.mounted) return;
  if (how == 'terminal') {
    final v = await attempt(
      context,
      () async => await s.far.ask('login', [id, true]) as Json,
    );
    if (v?['tab'] is! String || !context.mounted) return;
    return push(
      context,
      TerminalScreen(
        session: s,
        row: TerminalRow(
          id: '${v!['tab']}',
          workspaceId: '',
          workspace: '',
          label: 'Sign in',
          cwd: '',
          shell: '',
          locked: false,
          updated: 0,
        ),
      ),
    );
  }
  final v = await attempt(
    context,
    () async => await s.far.run('agent-login:start', [id, bin]) as Json,
  );
  if (v == null || !context.mounted) return;
  if (v['url'] == null) {
    return say(context, '${v['error'] ?? 'Already signed in'}');
  }
  if (how == 'there') {
    final st = await attempt(
      context,
      () async => await s.far.ask('new', ['web', '', v['url']]) as Json,
    );
    if (st == null || !context.mounted) return;
    unawaited(
      s.far
          .run('agent-login:wait')
          .then((r) {
            if (context.mounted) {
              say(context, r['ok'] == true ? 'Signed in' : '${r['error']}');
            }
          })
          .catchError((_) {}),
    );
    return push(
      context,
      PageScreen(session: s, id: '${st['tab']}', ws: '${st['workspace']}'),
    );
  }
  await openLink(context, '${v['url']}');
  if (!context.mounted) return;
  final done = await showSheet<bool>(context, (_) => _Code(session: s));
  if (done == true) {
    if (context.mounted) say(context, 'Signed in');
  } else {
    await s.far.run('agent-login:cancel').catchError((_) {});
  }
}

class _Code extends StatefulWidget {
  const _Code({required this.session});
  final Session session;
  @override
  State<_Code> createState() => _CodeState();
}

class _CodeState extends State<_Code> {
  final _text = TextEditingController();
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    _wait();
  }

  Future<void> _wait() async {
    final v = await attempt(
      context,
      () async => await widget.session.far.run('agent-login:wait') as Json,
    );
    if (!mounted) return;
    if (v?['ok'] != true && v != null) say(context, '${v['error']}');
    Navigator.pop(context, v?['ok'] == true);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 6, 22, 20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Paste the code',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Text(
          'The page shows it once you are signed in.',
          style: TextStyle(fontSize: 15, color: context.tones.muted),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          autocorrect: false,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(hintText: 'Code'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy || _text.text.trim().isEmpty
              ? null
              : () async {
                  setState(() => _busy = true);
                  await attempt(
                    context,
                    () => widget.session.far.run('agent-login:code', [
                      _text.text.trim(),
                    ]),
                  );
                },
          child: Text(_busy ? 'Signing in…' : 'Go on'),
        ),
      ],
    ),
  );
}

/// Another agent: from the public list, or a program of the desktop's.
class AddAgentScreen extends StatefulWidget {
  const AddAgentScreen({super.key, required this.session, required this.have});
  final Session session;
  final List<Json> have;
  @override
  State<AddAgentScreen> createState() => _AddAgentScreenState();
}

class _AddAgentScreenState extends State<AddAgentScreen> {
  final _find = TextEditingController();
  Timer? _due;
  int _n = 0;
  String? _busy;
  late final _have = {
    for (final p in widget.have) ...['${p['id']}', '${p['agentId']}'],
  };
  Session get s => widget.session;

  @override
  void dispose() {
    _due?.cancel();
    _find.dispose();
    super.dispose();
  }

  Future<void> _add(Json a) async {
    final id = '${a['id']}';
    setState(() => _busy = id);
    final conf = {
      'source': 'acp-registry',
      'agentId': id,
      'name': a['name'],
      'distribution': 'auto',
    };
    final v = await attempt(context, () async {
      await s.far.ask('provider', [
        id,
        {'new': conf},
      ]);
      return await s.far.run('acp-registry:prepare', [conf]);
    });
    if (!mounted) return;
    setState(() {
      _busy = null;
      if (v != null) _have.add(id);
    });
    if (v is Json) {
      say(
        context,
        v['status'] == 'ready'
            ? '${a['name']} is ready'
            : '${v['error'] ?? 'Added, but it can’t be started: ${v['status']}'}',
      );
    }
  }

  Future<void> _local() async {
    final name = await askText(
      context,
      title: 'Your own agent',
      hint: 'Name',
      note:
          'Any program of the desktop’s that speaks the Agent Client Protocol.',
      action: 'Next',
    );
    if (name == null || !mounted) return;
    final cmd = await askText(
      context,
      title: name,
      hint: 'my-agent --acp',
      note: 'The program and what follows its name',
      action: 'Add',
    );
    if (cmd == null || !mounted) return;
    final l = _AgentScreenState.split(cmd);
    final free = name
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    var id = free.isEmpty ? 'agent' : free;
    for (var i = 2; _have.contains(id); i++) {
      id = '$free-$i';
    }
    final v = await attempt(
      context,
      () => s.far.ask('provider', [
        id,
        {
          'new': {
            'source': 'local',
            'name': name,
            'bin': l.first,
            'args': l.skip(1).toList(),
          },
        },
      ]),
    );
    if (v != null && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return DeskPage(
      title: 'Add an agent',
      children: [
        Group(
          children: [
            Line(
              icon: LucideIcons.terminal,
              title: 'A program of your own',
              chevron: true,
              onTap: _local,
            ),
          ],
        ),
        const SectionTitle('From the ACP registry'),
        SearchField(
          controller: _find,
          hint: 'Find an agent',
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          onChanged: (_) {
            _due?.cancel();
            _due = Timer(
              const Duration(milliseconds: 300),
              () => setState(() => _n++),
            );
          },
        ),
        Loader(
          key: ValueKey(_n),
          load: () async =>
              rows(await s.far.run('acp-registry:search', [_find.text.trim()])),
          builder: (context, l, _) => l.isEmpty
              ? const Blank(icon: LucideIcons.searchX, title: 'None like that')
              : Group(
                  children: [
                    for (final a in l)
                      Line(
                        icon: LucideIcons.bot,
                        title: '${a['name']}',
                        subtitle: '${a['description']}',
                        trailing: _busy == a['id']
                            ? const Pulse()
                            : Tag(
                                _have.contains(a['id']) ? 'Added' : 'Add',
                                color: _have.contains(a['id'])
                                    ? t.muted
                                    : t.accent,
                              ),
                        onTap: _busy != null || _have.contains(a['id'])
                            ? null
                            : () => _add(a),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
