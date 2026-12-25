import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../screens/terminals.dart' show terminalAt;
import 'files.dart';
import 'kit.dart';
import 'spaces.dart' show does;

Future<void> openLink(BuildContext context, String url) => attempt(
  context,
  () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
);

/// Folders of the workspaces, each once.
Future<List<(String, String)>> projects(Session s) async {
  final v = await s.far.ask('tree') as Json, seen = <String, String>{};
  void add(Json w) {
    final c = '${w['cwd'] ?? ''}';
    if (c.isNotEmpty) seen.putIfAbsent(c, () => '${w['label']}');
  }

  final all = [
    ...rows(v['pinned']),
    for (final e in rows(v['list']))
      if (e['workspace'] is Json)
        e['workspace'] as Json
      else
        ...rows(e['workspaces']),
  ];
  // The one that is open comes first.
  for (final w in all) {
    if (w['id'] == v['active']) add(w);
  }
  all.forEach(add);
  // Chats work in folders that no workspace has.
  for (final r in s.threads?.rows ?? const []) {
    if (r.cwd.isNotEmpty) seen.putIfAbsent(r.cwd, () => base(r.cwd));
  }
  return [for (final e in seen.entries) (e.key, e.value)];
}

/// Git of the projects: branches, what is changed, worktrees.
class GitScreen extends StatefulWidget {
  const GitScreen({super.key, required this.session, this.dir});
  final Session session;
  final String? dir;
  @override
  State<GitScreen> createState() => _GitScreenState();
}

class _GitScreenState extends State<GitScreen> {
  late String? _dir = widget.dir;
  List<(String, String)> _all = const [];
  int _n = 0;
  final _find = TextEditingController();

  Session get s => widget.session;

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  Future<(String, List<String>, Json, List<Json>)> _load() async {
    _all = await projects(s);
    _dir ??= _all.firstOrNull?.$1;
    final d = _dir;
    if (d == null) return ('', <String>[], <String, dynamic>{}, <Json>[]);
    final [b, l, c, p] = await Future.wait([
      s.far.run('git:branch', [d]),
      s.far.run('git:branches', [d]),
      s.far.run('git:status', [d]),
      s.far.run('git:pull-requests', [d]),
    ]);
    return (
      b is String ? b : '',
      words(l),
      c is Json ? c : <String, dynamic>{},
      rows(p is Json ? p['pulls'] : null),
    );
  }

  Future<void> _checkout(String branch) async {
    final r = await attempt(
      context,
      () => s.far.run('git:checkout', [_dir, branch]),
    );
    if (!mounted || r is! Json) return;
    if (r['ok'] != true) say(context, '${r['error']}');
    setState(() => _n++);
  }

  Future<void> _worktree() async {
    if (!await confirm(
          context,
          title: 'New worktree?',
          text:
              'A second copy of ${base(_dir!)} with a branch of its own: a chat '
              'can work there without touching this one.',
          action: 'Create',
        ) ||
        !mounted) {
      return;
    }
    final r = await attempt(
      context,
      () => s.far.run('git:worktree-add', [_dir]),
    );
    if (!mounted || r is! Json) return;
    if (r['ok'] != true) return say(context, '${r['error']}');
    await _made('${r['path']}');
  }

  Future<void> _made(String path) => showActions(context, base(path), [
    (
      LucideIcons.messageCirclePlus,
      'Start a thread there',
      () {
        final app = Scope.of(context);
        Navigator.popUntil(context, (r) => r.isFirst);
        app.openNew(path);
      },
    ),
    (
      LucideIcons.squareTerminal,
      'Open a terminal there',
      () => terminalAt(context, s, path),
    ),
    (
      LucideIcons.layoutGrid,
      'New workspace on the desktop',
      () => does(context, s, 'new', ['workspace']),
    ),
  ]);

  void _choose() => showSheet<void>(
    context,
    (c) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
      children: [
        const SheetHead('Project'),
        Tiles(
          children: [
            for (final (dir, name) in _all)
              ChoiceTile(
                title: name,
                subtitle: dir,
                on: dir == _dir,
                onTap: () {
                  Navigator.pop(c);
                  setState(() => (_dir = dir, _n++));
                },
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Loader(
    key: ValueKey(_n),
    load: _load,
    builder: (context, v, again) {
      final t = context.tones;
      final (branch, branches, changed, pulls) = v;
      final q = _find.text.toLowerCase();
      final shown = [
        for (final b in branches)
          if (b.toLowerCase().contains(q)) b,
      ];
      return DeskPage(
        title: 'Git',
        subtitle: _dir == null ? null : base(_dir!),
        onRefresh: again,
        actions: [
          IconBtn(
            LucideIcons.chevronsUpDown,
            label: 'Choose a project',
            color: t.text,
            onTap: _choose,
          ),
        ],
        children: [
          if (branch.isEmpty)
            Blank(
              icon: LucideIcons.gitBranch,
              title: _dir == null ? 'No project yet' : 'No Git here',
              text: _dir == null
                  ? 'A workspace with a folder shows up here.'
                  : '${base(_dir!)} is not a Git repository.',
              action: _all.length > 1
                  ? OutlinedButton(
                      onPressed: _choose,
                      child: const Text('Choose another project'),
                    )
                  : null,
            )
          else ...[
            Group(
              children: [
                Line(
                  icon: LucideIcons.gitBranch,
                  title: branch,
                  subtitle: 'The branch it is on',
                  trailing: const SizedBox(),
                ),
                Line(
                  icon: LucideIcons.gitFork,
                  title: 'New worktree',
                  chevron: true,
                  onTap: _worktree,
                ),
                Line(
                  icon: LucideIcons.gitPullRequest,
                  title: 'Pull requests and issues',
                  subtitle: pulls.isEmpty ? null : '${pulls.length} open here',
                  chevron: true,
                  onTap: () => push(context, PullsScreen(session: s)),
                ),
              ],
            ),
            SectionTitle(
              changed.isEmpty
                  ? 'Nothing changed'
                  : '${changed.length} changed ${changed.length == 1 ? 'file' : 'files'}',
            ),
            if (changed.isNotEmpty)
              Group(
                children: [
                  for (final e in changed.entries.take(200))
                    Line(
                      icon: fileSign(e.key),
                      title: base(e.key),
                      subtitle: _short(up(e.key) ?? ''),
                      trailing: Tag(
                        switch (e.value) {
                          'U' => 'New',
                          'D' => 'Deleted',
                          _ => 'Changed',
                        },
                        color: switch (e.value) {
                          'U' => t.good,
                          'D' => t.bad,
                          _ => t.warn,
                        },
                      ),
                      onTap: e.value == 'D'
                          ? null
                          : () => openHostFile(context, s, e.key),
                    ),
                ],
              ),
            const SectionTitle('Branches'),
            if (branches.length > 7)
              SearchField(
                controller: _find,
                hint: 'Find a branch',
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                onChanged: (_) => setState(() {}),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Tiles(
                children: [
                  for (final b in shown.take(100))
                    ChoiceTile(
                      leading: Icon(
                        LucideIcons.gitBranch,
                        size: 18,
                        color: b == branch ? t.accent : t.dim,
                      ),
                      title: b,
                      on: b == branch,
                      onTap: b == branch ? null : () => _checkout(b),
                    ),
                ],
              ),
            ),
          ],
        ],
      );
    },
  );

  String _short(String p) => p.startsWith('$_dir')
      ? p.substring(_dir!.length).replaceFirst(RegExp(r'^[/\\]'), '')
      : p;
}

/// The open pull requests and issues of all projects.
class PullsScreen extends StatefulWidget {
  const PullsScreen({super.key, required this.session});
  final Session session;
  @override
  State<PullsScreen> createState() => _PullsScreenState();
}

class _PullsScreenState extends State<PullsScreen> {
  String _what = 'pulls', _filter = 'all', _sort = 'updated', _repo = '';
  final _find = TextEditingController();
  int _n = 0;
  Session get s => widget.session;

  static const _filters = {
    'pulls': [
      ('all', 'All open'),
      ('mine', 'Created by me'),
      ('review', 'Review requested'),
      ('ready', 'Ready for review'),
      ('drafts', 'Drafts'),
    ],
    'issues': [
      ('all', 'All open'),
      ('mine', 'Created by me'),
      ('assigned', 'Assigned to me'),
    ],
  };
  static const _sorts = [
    ('updated', 'Recently updated'),
    ('newest', 'Newest'),
    ('oldest', 'Oldest'),
  ];

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  Future<Json> _load() async {
    final dirs = [for (final (d, _) in await projects(s)) d];
    return await s.far.run('github:all-pull-requests', [dirs, _what]) as Json;
  }

  bool _has(Object? l, String me) => rows(l).any((x) => x['login'] == me);
  bool _fits(Json p, String me) {
    if (_repo.isNotEmpty && p['repo'] != _repo) return false;
    if (!switch (_filter) {
      'mine' => (p['author'] as Json?)?['login'] == me,
      'review' => _has(p['reviewRequests'], me),
      'ready' => p['isDraft'] != true,
      'drafts' => p['isDraft'] == true,
      'assigned' => _has(p['assignees'], me),
      _ => true,
    }) {
      return false;
    }
    final text =
        '${p['title']} ${p['repo']} #${p['number']} '
                '${(p['author'] as Json?)?['login']} ${p['headRefName'] ?? ''} '
                '${rows(p['labels']).map((l) => l['name']).join(' ')}'
            .toLowerCase();
    return _find.text.toLowerCase().split(' ').every(text.contains);
  }

  Future<void> _signIn() async {
    if (await signInToGithub(context, s) && mounted) setState(() => _n++);
  }

  @override
  Widget build(BuildContext context) => DeskPage(
    title: 'GitHub',
    actions: [
      IconBtn(
        LucideIcons.slidersHorizontal,
        label: 'Filter',
        color: _filter == 'all' && _sort == 'updated' && _repo.isEmpty
            ? context.tones.text
            : context.tones.accent,
        onTap: _choose,
      ),
    ],
    onRefresh: () async => setState(() => _n++),
    children: [
      Segments(
        items: const [('pulls', 'Pull requests'), ('issues', 'Issues')],
        at: _what,
        onPick: (v) => setState(() => (_what = v, _filter = 'all', _n++)),
      ),
      SearchField(
        controller: _find,
        hint: 'Title, project, number, author or label',
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        onChanged: (_) => setState(() {}),
      ),
      Loader(
        key: ValueKey(_n),
        load: _load,
        builder: (context, v, _) {
          _repos = words(v['repos']);
          if (v['error'] != null) {
            return Blank(
              icon: LucideIcons.gitPullRequest,
              title: v['auth'] == true
                  ? 'Not signed in to GitHub'
                  : 'Nothing to show',
              text: v['auth'] == true
                  ? 'The desktop signs in; the code is typed on this phone.'
                  : '${v['error']}',
              action: v['auth'] == true
                  ? FilledButton(
                      onPressed: _signIn,
                      child: const Text('Sign in to GitHub'),
                    )
                  : null,
            );
          }
          final key = _sort == 'updated' ? 'updatedAt' : 'createdAt';
          final l =
              [
                for (final p in rows(v['pulls']))
                  if (_fits(p, '${v['me']}')) p,
              ]..sort((a, b) {
                final c = '${b[key]}'.compareTo('${a[key]}');
                return _sort == 'oldest' ? -c : c;
              });
          if (l.isEmpty) {
            return Blank(
              icon: _what == 'pulls'
                  ? LucideIcons.gitPullRequest
                  : LucideIcons.circleDot,
              title: 'None open',
              text: _repos.isEmpty
                  ? 'None of the projects is on GitHub.'
                  : 'In ${_repos.length} ${_repos.length == 1 ? 'project' : 'projects'} on GitHub.',
            );
          }
          return Group(children: [for (final p in l) _one(p)]);
        },
      ),
    ],
  );
  List<String> _repos = const [];

  Widget _one(Json p) {
    final t = context.tones, draft = p['isDraft'] == true;
    final when = DateTime.tryParse('${p['updatedAt']}');
    return Line(
      icon: _what == 'issues'
          ? LucideIcons.circleDot
          : draft
          ? LucideIcons.gitPullRequestDraft
          : LucideIcons.gitPullRequest,
      title: '${p['title']}',
      subtitle: [
        '${p['repo']} #${p['number']}',
        '${(p['author'] as Json?)?['login'] ?? ''}',
        if (when != null) ago(when.millisecondsSinceEpoch),
      ].where((x) => x.isNotEmpty).join('  ·  '),
      trailing: draft ? Tag('Draft', color: t.muted) : const SizedBox(),
      onTap: () => showActions(context, '${p['title']}', [
        (
          LucideIcons.squareArrowOutUpRight,
          'Open on this phone',
          () => openLink(context, '${p['url']}'),
        ),
        (
          LucideIcons.monitor,
          'Open in the desktop’s browser',
          () => does(context, s, 'new', ['web', '', '${p['url']}']),
        ),
        (LucideIcons.copy, 'Copy link', () => copy(context, '${p['url']}')),
      ]),
    );
  }

  void _choose() => showSheet<void>(
    context,
    (_) => StatefulBuilder(
      builder: (c, again) {
        void set(VoidCallback f) {
          setState(f);
          again(() {});
        }

        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
          children: [
            const SheetHead('Show'),
            Tiles(
              children: [
                for (final (id, n) in _filters[_what]!)
                  ChoiceTile(
                    title: n,
                    on: _filter == id,
                    onTap: () => set(() => _filter = id),
                  ),
              ],
            ),
            const SheetHead('Order'),
            Tiles(
              children: [
                for (final (id, n) in _sorts)
                  ChoiceTile(
                    title: n,
                    on: _sort == id,
                    onTap: () => set(() => _sort = id),
                  ),
              ],
            ),
            if (_repos.length > 1) ...[
              const SheetHead('Project'),
              Tiles(
                children: [
                  for (final r in ['', ..._repos])
                    ChoiceTile(
                      title: r.isEmpty ? 'All projects' : r,
                      on: _repo == r,
                      onTap: () => set(() => _repo = r),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    ),
  );
}

/// The desktop signs in with a code; it is typed in on any device.
Future<bool> signInToGithub(BuildContext context, Session s) async {
  final v = await attempt(
    context,
    () async => await s.far.run('github:login-start') as Json,
  );
  if (v == null || !context.mounted) return false;
  if (v['code'] == null) {
    say(context, '${v['error'] ?? 'Signed in'}');
    return v['ok'] == true;
  }
  final ok = await showSheet<bool>(
    context,
    (_) => _Github(session: s, code: '${v['code']}'),
  );
  if (ok != true) await s.far.run('github:login-cancel').catchError((_) {});
  return ok == true;
}

class _Github extends StatefulWidget {
  const _Github({required this.session, required this.code});
  final Session session;
  final String code;
  @override
  State<_Github> createState() => _GithubState();
}

class _GithubState extends State<_Github> {
  @override
  void initState() {
    super.initState();
    _wait();
  }

  Future<void> _wait() async {
    final v = await attempt(
      context,
      () async => await widget.session.far.run('github:login-wait') as Json,
    );
    if (!mounted) return;
    if (v?['ok'] == true) return Navigator.pop(context, true);
    if (v != null) say(context, '${v['error']}');
    Navigator.pop(context, false);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 6, 22, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Sign in to GitHub',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            'Type this code at github.com/login/device. The desktop goes on by itself.',
            style: TextStyle(fontSize: 15, height: 1.45, color: t.muted),
          ),
          const SizedBox(height: 18),
          Tap(
            onTap: () => copy(context, widget.code),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 20),
              decoration: ShapeDecoration(color: t.tile, shape: squircle(22)),
              child: Text(
                widget.code,
                textAlign: TextAlign.center,
                style: mono.copyWith(
                  fontSize: 27,
                  letterSpacing: 3,
                  fontWeight: FontWeight.w600,
                  color: t.text,
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () async {
              await copy(context, widget.code);
              if (context.mounted) {
                await openLink(context, 'https://github.com/login/device');
              }
            },
            child: const Text('Copy and open GitHub'),
          ),
        ],
      ),
    );
  }
}
