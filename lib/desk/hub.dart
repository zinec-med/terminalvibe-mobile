import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'agents.dart';
import 'far.dart';
import 'files.dart';
import 'git.dart';
import 'kit.dart';
import 'live.dart';
import 'more.dart';
import 'options.dart';
import 'page.dart';
import 'spaces.dart';
import 'tasks.dart';
import 'usage.dart';

/// The whole desktop in the hand: its window as it is now, and the way to all it can do.
class HubPage extends StatefulWidget {
  const HubPage({super.key, required this.session, required this.shown});
  final Session session;
  final bool shown;
  @override
  State<HubPage> createState() => _HubPageState();
}

class _HubPageState extends State<HubPage> {
  Json _state = const {}, _tree = const {};
  Timer? _timer;
  int _turn = 0;

  /// What each line of the index says about the desktop as it is now.
  String _git = '', _tasks = '', _spent = '', _snippets = '';
  int _changed = 0;
  Session get s => widget.session;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _look());
    _look();
  }

  @override
  void didUpdateWidget(HubPage old) {
    super.didUpdateWidget(old);
    if (widget.shown && !old.shown) {
      _turn = 0;
      _look();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _look() async {
    final far = s.reach;
    if (!widget.shown || far == null || !s.online || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final turn = _turn++;
    Future<void> get(Future<void> Function() f) async {
      try {
        await f();
        if (mounted) setState(() {});
      } catch (_) {
        // That line stays as it was; the bar above says when all is gone.
      }
    }

    await Future.wait([
      get(() async => _state = await far.ask('state') as Json),
      get(() async => _tree = await far.ask('tree') as Json),
      get(() async {
        final v = await far.run('tasks:list') as Json;
        final n = rows(v['tasks']).length;
        final cpu = ((v['system'] as Json?)?['cpu'] ?? 0) as num;
        _tasks = '${n == 0 ? 'none' : '$n running'}  ${cpu.round()}% cpu';
      }),
      if (turn % 4 == 0)
        get(() async {
          final d = _folder;
          if (d.isEmpty) {
            _git = '';
            return;
          }
          final b = await far.run('git:branch', [d]);
          final c = await far.run('git:status', [d]);
          _git = b is String ? b : '';
          _changed = c is Json ? c.length : 0;
        }),
      // These cost the desktop some reading: once per visit is enough.
      if (turn == 0) ...[
        get(() async {
          final v = await far.run('usage:stats', [
            {'range': '24h', 'env': 'all', 'provider': 'all'},
            false,
          ]);
          final c = ((v as Json)['totals'] as Json)['cost'];
          _spent = '${dollars((c ?? 0) as num)} today';
        }),
        get(() async {
          final n = (await far.ask('snippets') as List).length;
          _snippets = n == 0 ? '' : '$n';
        }),
      ],
    ]);
  }

  List<Json> get _spaces => [
    ...rows(_tree['pinned']),
    for (final e in rows(_tree['list']))
      if (e['workspace'] is Json)
        e['workspace'] as Json
      else
        ...rows(e['workspaces']),
  ];
  Json? get _here => _spaces.where((w) => w['on'] == true).firstOrNull;

  /// Where one works now: the workspace's folder, or the open tab's.
  String get _folder {
    final w = _here;
    if (w == null) return '';
    if ('${w['cwd'] ?? ''}'.isNotEmpty) return '${w['cwd']}';
    for (final g in rows(w['groups'])) {
      for (final t in rows(g['tabs'])) {
        if (t['on'] == true && '${t['cwd'] ?? ''}'.isNotEmpty) {
          return '${t['cwd']}';
        }
      }
    }
    return '';
  }

  Future<void> _go(Widget page) async {
    await push(context, page);
    unawaited(_look());
  }

  /// Nothing here without a word: a desktop that can't do it yet is told of.
  Widget _older(EdgeInsets pad) => ListView(
    padding: EdgeInsets.only(top: pad.top, bottom: pad.bottom + 120),
    children: [
      LinkBar(session: s),
      if (s.online && s.asked)
        Blank(
          title: '${s.name} needs a newer TerminalVibe',
          text:
              'This phone can control the whole desktop: its window live, the browser, files, Git, tasks and all settings.\n\n'
              'The version running there can’t be controlled yet. Install a newer one on that computer and start it. Until then threads and terminals work as before.',
          action: OutlinedButton(
            onPressed: () => attempt(context, () async {
              await s.lookAgain();
              if (mounted && s.reach == null) {
                say(context, 'Still the older version');
              }
            }),
            child: const Text('Look again'),
          ),
        )
      else if (s.online)
        const Padding(
          padding: EdgeInsets.only(top: 80),
          child: Center(child: Pulse(size: 26)),
        )
      else
        const Blank(
          title: 'Not connected',
          text: 'The desktop appears here as soon as it can be reached.',
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final t = context.tones, pad = MediaQuery.paddingOf(context);
    final waits = _state['secrets'] is int ? _state['secrets'] as int : 0;
    final here = _here, spaces = _spaces;
    final tabs = [
      if (here != null)
        for (final g in rows(here['groups'])) ...rows(g['tabs']),
    ];
    final pages = [
      for (final w in spaces)
        for (final g in rows(w['groups']))
          for (final x in rows(g['tabs']))
            if (x['kind'] == 'web') x,
    ];
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        if (s.reach == null) return _older(pad);
        return ListView(
          padding: EdgeInsets.only(top: pad.top, bottom: pad.bottom + 120),
          children: [
            LinkBar(session: s),
            _Preview(
              session: s,
              shown: widget.shown && s.online,
              onTap: () => _go(LiveScreen(session: s)),
            ),
            if (here != null)
              _Strip(
                tabs: tabs,
                onTap: (x) async {
                  await openTab(context, s, here, x);
                  unawaited(_look());
                },
                onHold: (x) async {
                  await farMenu(
                    context,
                    s,
                    'tab',
                    '${x['id']}',
                    title: '${x['label']}',
                  );
                  unawaited(_look());
                },
              ),
            const SizedBox(height: 14),
            if (waits > 0)
              IndexLine(
                'Secrets',
                waits == 1 ? 'an agent asks' : '$waits asked for',
                ink: t.warn,
                onTap: () => _go(SecretsScreen(session: s)),
              ),
            IndexLine(
              'Workspaces',
              spaces.map((w) => w['label']).join(', '),
              onTap: () => _go(SpacesScreen(session: s)),
            ),
            IndexLine(
              'Files',
              _folder.isEmpty ? '~' : base(_folder),
              onTap: () => _go(
                FolderScreen(
                  session: s,
                  path: _folder.isEmpty ? null : _folder,
                ),
              ),
            ),
            IndexLine(
              'Browser',
              pages.isEmpty ? '' : pages.map((x) => x['label']).join(', '),
              onTap: _browse,
            ),
            IndexLine(
              'Git',
              _git,
              extra: _changed == 0 ? '' : '±$_changed',
              onTap: () => _go(
                GitScreen(session: s, dir: _folder.isEmpty ? null : _folder),
              ),
            ),
            IndexLine(
              'Pull requests',
              '',
              onTap: () => _go(PullsScreen(session: s)),
            ),
            IndexLine(
              'Tasks',
              _tasks,
              onTap: () => _go(TasksScreen(session: s)),
            ),
            IndexLine(
              'Usage',
              _spent,
              onTap: () => _go(UsageScreen(session: s)),
            ),
            IndexLine(
              'Snippets',
              _snippets,
              last: true,
              onTap: () => _go(SnippetsScreen(session: s)),
            ),
            const SizedBox(height: 26),
            _Words([
              ('Agents', () => _go(AgentsScreen(session: s))),
              ('Skills', () => _go(SkillsScreen(session: s))),
              ('SSH hosts', () => _go(HostsScreen(session: s))),
              if (waits == 0) ('Secrets', () => _go(SecretsScreen(session: s))),
              ('Profiles', () => _go(ProfilesScreen(session: s))),
              ('Themes', () => _go(ThemesScreen(session: s))),
              ('History', () => _go(HistoryScreen(session: s))),
              ('Shortcuts', () => _go(CommandsScreen(session: s))),
              ('All settings', () => _go(OptionsScreen(session: s))),
            ]),
          ],
        );
      },
    );
  }

  Future<void> _browse() async {
    final made = await showSheet<(String, String)>(
      context,
      (_) => _Browser(session: s),
    );
    if (made != null && mounted) {
      await _go(PageScreen(session: s, ws: made.$1, id: made.$2));
    }
  }
}

/// The open workspace's tabs, as they lie beside each other there.
class _Strip extends StatefulWidget {
  const _Strip({required this.tabs, required this.onTap, required this.onHold});
  final List<Json> tabs;
  final ValueChanged<Json> onTap, onHold;
  @override
  State<_Strip> createState() => _StripState();
}

class _StripState extends State<_Strip> {
  final _open = GlobalKey();
  Object? _at;

  /// The open tab is in sight, also when it is the twelfth.
  void _reach() {
    final now = widget.tabs.where((x) => x['on'] == true).firstOrNull?['id'];
    if (now == _at) return;
    _at = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_open.currentContext case final c?) {
        Scrollable.of(c).position.ensureVisible(
          c.findRenderObject()!,
          alignment: 0.5,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _reach();
    final t = context.tones, tabs = widget.tabs;
    return SizedBox(
      height: 46,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(children: [for (final x in tabs) _tab(t, x)]),
      ),
    );
  }

  Widget _tab(Tones t, Json x) {
    final on = x['on'] == true;
    return Tap(
      key: on ? _open : null,
      onTap: () => widget.onTap(x),
      onLongPress: () => widget.onHold(x),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 190),
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${x['label']}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                color: on ? t.text : t.muted,
              ),
            ),
            const SizedBox(height: 5),
            Container(
              width: 16,
              height: 2.5,
              decoration: ShapeDecoration(
                color:
                    paint(x['color']) ??
                    (on ? t.accent : t.accent.withValues(alpha: 0)),
                shape: squircle(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What is seldom needed: only its names, in two columns.
class _Words extends StatelessWidget {
  const _Words(this.l);
  final List<(String, VoidCallback)> l;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 22),
    child: LayoutBuilder(
      builder: (_, box) => Wrap(
        children: [
          for (final (name, go) in l)
            Tap(
              onTap: go,
              child: Container(
                width: box.maxWidth / 2,
                height: 44,
                alignment: Alignment.centerLeft,
                child: Text(
                  name,
                  style: TextStyle(
                    fontSize: 16,
                    letterSpacing: -0.2,
                    color: context.tones.muted,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// The browser tabs that are open, and an address for another.
class _Browser extends StatefulWidget {
  const _Browser({required this.session});
  final Session session;
  @override
  State<_Browser> createState() => _BrowserState();
}

class _BrowserState extends State<_Browser> {
  final _url = TextEditingController();
  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _new() async {
    final v = await attempt(
      context,
      () async =>
          await widget.session.far.ask('new', ['web', '', _url.text.trim()])
              as Json,
    );
    if (v != null && mounted) {
      Navigator.pop(context, ('${v['workspace']}', '${v['tab']}'));
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
    children: [
      const SheetHead('The desktop’s browser'),
      TextField(
        controller: _url,
        autocorrect: false,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.go,
        onSubmitted: (_) => _new(),
        decoration: InputDecoration(
          hintText: 'Search or type an address',
          suffixIcon: IconBtn(
            LucideIcons.arrowRight,
            label: 'Open',
            onTap: _new,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Loader(
        load: () async => await widget.session.far.ask('tree') as Json,
        builder: (context, v, _) {
          final l = <(Json, Json)>[
            for (final w in [
              ...rows(v['pinned']),
              for (final e in rows(v['list']))
                if (e['workspace'] is Json)
                  e['workspace'] as Json
                else
                  ...rows(e['workspaces']),
            ])
              for (final g in rows(w['groups']))
                for (final t in rows(g['tabs']))
                  if (t['kind'] == 'web') (w, t),
          ];
          return Tiles(
            children: [
              for (final (w, t) in l)
                ChoiceTile(
                  leading: const Icon(LucideIcons.globe, size: 20),
                  title: '${t['label']}',
                  subtitle: '${t['url'] ?? ''}'.isEmpty
                      ? '${w['label']}'
                      : '${t['url']}',
                  onTap: () =>
                      Navigator.pop(context, ('${w['id']}', '${t['id']}')),
                ),
            ],
          );
        },
      ),
    ],
  );
}

class _Preview extends StatefulWidget {
  const _Preview({
    required this.session,
    required this.shown,
    required this.onTap,
  });
  final Session session;
  final bool shown;
  final VoidCallback onTap;
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  late final _feed = Feed(widget.session, width: 900)..asleep = !widget.shown;
  final _lens = Lens();

  @override
  void didUpdateWidget(_Preview old) {
    super.didUpdateWidget(old);
    _feed.asleep = !widget.shown;
  }

  @override
  void dispose() {
    _feed.dispose();
    _lens.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    // Under another page it needn't move.
    _feed.asleep =
        !widget.shown ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.of(context)?.isCurrent == false;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
      child: Tap(
        label: 'Open the live window',
        scale: 0.985,
        onTap: widget.onTap,
        child: ListenableBuilder(
          listenable: _feed,
          builder: (context, _) => Container(
            foregroundDecoration: ShapeDecoration(
              shape: squircle(20, side: BorderSide(color: t.border)),
            ),
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: squircle(20)),
              child: AspectRatio(
                aspectRatio: _feed.window.isEmpty
                    ? 1200 / 684
                    : _feed.window.aspectRatio.clamp(1.1, 2.4),
                child: ColoredBox(
                  color: t.back,
                  child: Pane(feed: _feed, lens: _lens, touch: false),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
