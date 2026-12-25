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
        if (s.reach == null) return const SizedBox();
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
              _Entry(
                'Secrets',
                waits == 1 ? 'an agent asks' : '$waits asked for',
                ink: t.warn,
                onTap: () => _go(SecretsScreen(session: s)),
              ),
            _Entry(
              'Workspaces',
              spaces.map((w) => w['label']).join(', '),
              onTap: () => _go(SpacesScreen(session: s)),
            ),
            _Entry(
              'Files',
              _folder.isEmpty ? '~' : base(_folder),
              onTap: () => _go(FolderScreen(session: s, path: _folder)),
            ),
            _Entry(
              'Browser',
              pages.isEmpty ? '' : pages.map((x) => x['label']).join(', '),
              onTap: _browse,
            ),
            _Entry(
              'Git',
              _git,
              extra: _changed == 0 ? '' : '±$_changed',
              onTap: () => _go(
                GitScreen(session: s, dir: _folder.isEmpty ? null : _folder),
              ),
            ),
            _Entry(
              'Pull requests',
              '',
              onTap: () => _go(PullsScreen(session: s)),
            ),
            _Entry('Tasks', _tasks, onTap: () => _go(TasksScreen(session: s))),
            _Entry('Usage', _spent, onTap: () => _go(UsageScreen(session: s))),
            _Entry(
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
class _Strip extends StatelessWidget {
  const _Strip({required this.tabs, required this.onTap, required this.onHold});
  final List<Json> tabs;
  final ValueChanged<Json> onTap, onHold;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return SizedBox(
      height: 46,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: tabs.length,
        itemBuilder: (_, i) {
          final x = tabs[i], on = x['on'] == true;
          return Tap(
            onTap: () => onTap(x),
            onLongPress: () => onHold(x),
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
        },
      ),
    );
  }
}

/// A line of the index: what there is, and how it stands with it now.
class _Entry extends StatelessWidget {
  const _Entry(
    this.name,
    this.now, {
    this.extra = '',
    this.ink,
    this.last = false,
    required this.onTap,
  });
  final String name, now, extra;
  final Color? ink;
  final bool last;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 58,
        margin: const EdgeInsets.symmetric(horizontal: 22),
        decoration: last
            ? null
            : BoxDecoration(
                border: Border(bottom: BorderSide(color: t.line)),
              ),
        child: Row(
          children: [
            Text(
              name,
              style: TextStyle(
                fontSize: 22,
                letterSpacing: -0.7,
                fontWeight: FontWeight.w500,
                color: ink ?? t.text,
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Text(
                now,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: mono.copyWith(fontSize: 13, color: ink ?? t.muted),
              ),
            ),
            if (extra.isNotEmpty) ...[
              const SizedBox(width: 9),
              Text(extra, style: mono.copyWith(fontSize: 13, color: t.warn)),
            ],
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
