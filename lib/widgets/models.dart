import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../reach.dart';
import '../session.dart';
import '../theme.dart';
import 'common.dart';

/// One model, as the picker shows it.
class ModelRow {
  const ModelRow({
    required this.agent,
    required this.id,
    required this.name,
    this.whose = '',
    this.efforts = const [],
    this.usual = '',
    this.fast = false,
  });
  final String agent, id, name, whose, usual;
  final List<(String, String)> efforts;
  final bool fast;
  String get key => '$agent:$id';

  /// The agent's name is above the list already.
  String get short => agent == 'claude' && name.startsWith('Claude ')
      ? name.substring(7)
      : name;

  /// "Opus" of "Claude Opus 5.6".
  String get family => short.split(' ').first;

  /// What it is good for, or whose it is.
  String get about => whose.isNotEmpty
      ? whose
      : agent != 'claude'
      ? ''
      : switch (family) {
          'Fable' => 'For the most demanding work',
          'Opus' => 'For long and complex work',
          'Sonnet' => 'Quick and clever, for every day',
          'Haiku' => 'The fastest, for small tasks',
          _ => '',
        };
}

/// Which come first, and which wait behind "More models": of Claude's the newest of each kind, of a long list its start.
(List<ModelRow>, List<ModelRow>) sorted(List<ModelRow> l, String chosen) {
  final first = <ModelRow>[], more = <ModelRow>[], seen = <String>{};
  final claude = l.isNotEmpty && l.first.agent == 'claude';
  for (final (i, m) in l.indexed) {
    final main = claude ? seen.add(m.family) : l.length <= 7 || i < 5;
    (main || m.id == chosen ? first : more).add(m);
  }
  return (first, more);
}

/// Which model a thread runs with, how hard it thinks, and how fast.
class ModelSheet extends StatefulWidget {
  const ModelSheet({super.key, required this.session, required this.thread});
  final Session session;
  final String thread;
  @override
  State<ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends State<ModelSheet> {
  static const _starred = '';
  late final _store = widget.session.open(widget.thread);
  final _models = <String, List<ModelRow>>{}, _failed = <String, String>{};
  final _query = TextEditingController();
  List<({String id, String name, String icon})>? _agents;
  Set<String> _favs = {};
  bool _ultraThere = false, _all = false, _seeking = false;
  String? _error;

  /// The agent whose models are shown; empty: the starred ones.
  String? _tab;

  /// Chosen here, until the desktop says so itself.
  String? _harness, _model, _effort;
  bool _fast = false, _ultra = false;

  Reach? get _reach {
    final r = widget.session.reach;
    return r != null && r.knows('picker') ? r : null;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    widget.session.leave(widget.thread);
    super.dispose();
  }

  String get _agent => _harness ?? _store.head?.picks.harness ?? '';
  String get _at => _model ?? _store.head?.picks.model ?? '';
  ModelRow? get _chosen {
    final l = _models[_agent];
    return l?.where((m) => m.id == _at).firstOrNull ?? l?.firstOrNull;
  }

  Future<void> _load() async {
    try {
      if (_reach case final r?) {
        final v = await r.ask('picker', [widget.thread]) as Json;
        if (!mounted) return;
        final p = v['pick'] as Json;
        setState(() {
          _agents = [
            for (final a in rows(v['agents']))
              (id: '${a['id']}', name: '${a['name']}', icon: '${a['bin']}'),
          ];
          _harness = '${p['harness']}';
          _model = '${p['model']}';
          _effort = '${p['effort']}';
          _fast = p['fast'] == true;
          _ultra = p['ultra'] == true;
          _ultraThere = v['ultra'] == true;
          _favs = words(v['favs']).toSet();
        });
      } else {
        final l = await widget.session.desktop.agents(thread: widget.thread);
        if (!mounted) return;
        setState(
          () => _agents = [
            for (final a in l) (id: a.id, name: a.name, icon: a.icon),
          ],
        );
      }
      await _fill(_agent);
      // The starred ones may be of any agent.
      for (final h in _favs.map((f) => f.split(':').first).toSet()) {
        unawaited(_fill(h));
      }
    } catch (e) {
      if (mounted) setState(() => _error = told(e));
    }
  }

  /// Which models an agent has takes the desktop a while: only of the one that is looked at.
  Future<void> _fill(String agent, {bool again = false}) async {
    if (agent.isEmpty || !again && _models.containsKey(agent)) return;
    List<ModelRow> l;
    String? wrong;
    try {
      if (_reach case final r?) {
        final v = await r.ask('models', [widget.thread, agent, again]) as Json;
        wrong = v['failed'] as String?;
        l = [
          for (final m in rows(v['models']))
            ModelRow(
              agent: agent,
              id: '${m['id']}',
              name: '${m['name']}',
              whose: '${m['whose'] ?? ''}',
              usual: '${m['defaultEffort'] ?? ''}',
              fast: m['fast'] == true,
              efforts: [
                for (final e in rows(m['efforts']))
                  ('${e['id']}', '${e['name']}'),
              ],
            ),
        ];
      } else {
        final a = await widget.session.desktop.agents(
          thread: widget.thread,
          harness: agent,
        );
        l = [
          for (final m
              in a.where((a) => a.id == agent).firstOrNull?.models ?? [])
            ModelRow(
              agent: agent,
              id: m.id,
              name: m.name,
              usual: m.defaultEffort,
              efforts: [for (final e in m.efforts) (e.id, e.name)],
            ),
        ];
      }
    } catch (e) {
      (l, wrong) = (const [], told(e));
    }
    if (!mounted) return;
    setState(() {
      _models[agent] = l;
      wrong == null ? _failed.remove(agent) : _failed[agent] = wrong;
    });
  }

  Future<void> _send({
    String? harness,
    String? model,
    String? effort,
    bool? fast,
    bool? ultra,
  }) => attempt(context, () async {
    await widget.session.desktop.setPicks(
      thread: widget.thread,
      harness: harness,
      model: model,
      effort: effort,
      fast: fast,
      ultra: ultra,
    );
    widget.session.desktop.refresh();
  });

  void _choose(ModelRow m) {
    HapticFeedback.selectionClick();
    setState(() {
      _ultraThere = m.agent == 'claude' && _reach != null;
      _harness = m.agent;
      _model = m.id;
      // A level it doesn't have becomes its own.
      if (!m.efforts.any((e) => e.$1 == _level)) _effort = 'default';
    });
    _send(harness: m.agent, model: m.id);
  }

  String get _level => _effort ?? _store.head?.picks.effort ?? 'default';

  void _star(ModelRow m) {
    final r = _reach;
    if (r == null) return;
    HapticFeedback.mediumImpact();
    final on = !_favs.contains(m.key);
    setState(() => on ? _favs.add(m.key) : _favs.remove(m.key));
    attempt(context, () => r.ask('star', [m.key, on]));
  }

  void _show(String tab) {
    HapticFeedback.selectionClick();
    setState(() {
      _tab = tab;
      _all = false;
    });
    _fill(tab);
  }

  void _seek() {
    setState(() {
      _seeking = !_seeking;
      _query.clear();
    });
    // It looks through every agent.
    for (final a
        in _agents ?? const <({String id, String name, String icon})>[]) {
      _fill(a.id);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      if (_error != null) {
        return SizedBox(
          height: 240,
          child: Blank(icon: LucideIcons.wifiOff, title: _error!),
        );
      }
      final agents = _agents;
      if (agents == null || _store.head == null) {
        return const SizedBox(
          height: 260,
          child: Center(child: Pulse(size: 24)),
        );
      }
      final t = context.tones, q = _query.text.trim().toLowerCase();
      final tab = _tab ?? _agent;
      final name = {for (final a in agents) a.id: a.name};
      final icon = {for (final a in agents) a.id: a.icon};
      final found = [
        for (final a in agents)
          for (final m in _models[a.id] ?? const <ModelRow>[])
            if ('${m.name} ${m.whose} ${a.name} ${m.id}'.toLowerCase().contains(
              q,
            ))
              m,
      ];
      final mixed = _seeking || tab == _starred;
      final (first, more) = _seeking
          ? (found.take(60).toList(), const <ModelRow>[])
          : tab == _starred
          ? (
              found.where((m) => _favs.contains(m.key)).toList(),
              const <ModelRow>[],
            )
          : sorted(_models[tab] ?? const [], tab == _agent ? _at : '');
      final chosen = _chosen;
      // How it thinks belongs to the model that is chosen: not in sight of another agent's.
      final here = !_seeking && (tab == _starred || tab == _agent);
      ChoiceTile tile(ModelRow m, {bool old = false}) => ChoiceTile(
        leading: mixed ? AgentIcon(icon[m.agent] ?? '', size: 20) : null,
        title: m.short,
        subtitle: mixed && m.about.isEmpty
            ? name[m.agent] ?? ''
            : old
            ? m.whose
            : m.about,
        on: m.agent == _agent && m.id == chosen?.id,
        starred: _reach == null ? null : _favs.contains(m.key),
        onStar: () => _star(m),
        onTap: () => _choose(m),
      );
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
        children: [
          if (_seeking)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
              child: TextField(
                controller: _query,
                autofocus: true,
                autocorrect: false,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Models of all agents',
                  prefixIcon: Icon(LucideIcons.search, size: 18, color: t.dim),
                  suffixIcon: IconBtn(
                    LucideIcons.x,
                    label: 'Close search',
                    onTap: _seek,
                  ),
                ),
              ),
            )
          else
            SheetHead(
              'Model',
              trailing: IconBtn(
                LucideIcons.search,
                label: 'Search models',
                color: t.text,
                fill: t.hover,
                box: 40,
                size: 18,
                onTap: _seek,
              ),
            ),
          if (!_seeking && (agents.length > 1 || _favs.isNotEmpty))
            _Rail(
              at: tab,
              items: [
                if (_favs.isNotEmpty) (id: _starred, name: 'Starred', icon: ''),
                ...agents,
              ],
              onPick: _show,
            ),
          if (first.isEmpty && !_seeking && tab != _starred)
            SizedBox(
              height: 130,
              child: Center(
                child: _models.containsKey(tab)
                    ? TextButton(
                        onPressed: () {
                          setState(() => _models.remove(tab));
                          _fill(tab, again: true);
                        },
                        child: Text(
                          '${_failed[tab] ?? 'No models'}. Try again',
                          textAlign: TextAlign.center,
                        ),
                      )
                    : const Pulse(size: 22),
              ),
            )
          else if (first.isEmpty)
            SizedBox(
              height: 110,
              child: Center(
                child: Text(
                  _seeking ? 'No models match' : 'Star a model to keep it here',
                  style: TextStyle(color: t.dim),
                ),
              ),
            )
          else
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Tiles(
                children: [
                  for (final m in first) tile(m),
                  // The older ones say no more than their names.
                  if (_all)
                    for (final m in more) tile(m, old: true),
                  if (more.isNotEmpty)
                    ChoiceTile(
                      title: _all ? 'Fewer models' : 'More models',
                      quiet: true,
                      trailing: Icon(
                        _all ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                        size: 18,
                        color: t.dim,
                      ),
                      onTap: () => setState(() => _all = !_all),
                    ),
                ],
              ),
            ),
          if (!_seeking && first.isNotEmpty && _failed[tab] != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 6, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Couldn’t load them all: ${_failed[tab]}',
                      style: TextStyle(fontSize: 13.5, color: t.muted),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _fill(tab, again: true),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          if (here && chosen != null && chosen.efforts.length > 1) ...[
            const SizedBox(height: 12),
            EffortSlider(
              model: chosen,
              at: _level,
              onPick: (e) {
                setState(() => _effort = e);
                _send(effort: e);
              },
            ),
          ],
          if (here &&
              _reach != null &&
              ((chosen?.fast ?? false) || _ultraThere)) ...[
            const SizedBox(height: 12),
            Tiles(
              children: [
                if (chosen?.fast ?? false)
                  _Switch(
                    icon: LucideIcons.zap,
                    title: 'Fast',
                    subtitle: 'Answers sooner, and uses up more',
                    on: _fast,
                    onChanged: (v) {
                      setState(() => _fast = v);
                      _send(fast: v);
                    },
                  ),
                if (_ultraThere)
                  _Switch(
                    icon: LucideIcons.infinity,
                    title: 'Ultracode',
                    subtitle: 'Many agents work on it at once',
                    on: _ultra,
                    onChanged: (v) {
                      setState(() => _ultra = v);
                      _send(ultra: v);
                    },
                  ),
              ],
            ),
          ],
        ],
      );
    },
  );
}

/// The title of a sheet that is made of tiles.
class SheetHead extends StatelessWidget {
  const SheetHead(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 2, 2, 12),
    child: SizedBox(
      height: 40,
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 22,
                letterSpacing: -0.4,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    ),
  );
}

/// Tiles that belong together: round where the group ends, nearly straight where they meet.
class Tiles extends StatelessWidget {
  const Tiles({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, c) in children.indexed) ...[
        if (i > 0) const SizedBox(height: 3),
        _Place(first: i == 0, last: i == children.length - 1, child: c),
      ],
    ],
  );
}

class _Place extends InheritedWidget {
  const _Place({required this.first, required this.last, required super.child});
  final bool first, last;
  static BorderRadius of(BuildContext context, {bool on = false}) {
    final p = context.dependOnInheritedWidgetOfExactType<_Place>();
    const big = Radius.circular(24), small = Radius.circular(7);
    return BorderRadius.vertical(
      top: on || (p?.first ?? true) ? big : small,
      bottom: on || (p?.last ?? true) ? big : small,
    );
  }

  @override
  bool updateShouldNotify(_Place old) => old.first != first || old.last != last;
}

/// One of several. The chosen one stands out by its colour and its shape.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle = '',
    this.on = false,
    this.quiet = false,
    this.starred,
    this.trailing,
    this.tint,
    this.onTap,
    this.onStar,
  });
  final Color? tint;
  final Widget? leading, trailing;
  final String title, subtitle;
  final bool on, quiet;

  /// Null: it can't be starred.
  final bool? starred;
  final VoidCallback? onTap, onStar;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Semantics(
      selected: on,
      child: Tap(
        scale: 0.985,
        onTap: onTap,
        onLongPress: starred == null ? null : onStar,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          constraints: BoxConstraints(
            minHeight: quiet || subtitle.isEmpty ? 50 : 60,
          ),
          padding: const EdgeInsets.fromLTRB(18, 9, 12, 9),
          decoration: ShapeDecoration(
            color: on
                ? Color.alphaBlend(
                    t.accent.withValues(alpha: t.dark ? 0.2 : 0.13),
                    t.surface,
                  )
                : t.tile,
            shape: RoundedSuperellipseBorder(
              borderRadius: _Place.of(context, on: on),
            ),
          ),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 14)],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: quiet ? 15 : 16,
                        letterSpacing: -0.1,
                        fontWeight: quiet ? FontWeight.w500 : FontWeight.w600,
                        color: tint ?? (quiet ? t.muted : t.text),
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.3,
                          color: t.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (starred != null && (on || starred!))
                IconBtn(
                  starred! ? Icons.star_rounded : LucideIcons.star,
                  label: starred! ? 'Remove star' : 'Star',
                  box: 40,
                  size: starred! ? 21 : 17,
                  color: starred! ? t.warn : t.muted,
                  onTap: onStar,
                ),
              if (trailing != null)
                Padding(padding: const EdgeInsets.all(6), child: trailing),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (c, a) => ScaleTransition(
                  scale: a,
                  child: FadeTransition(opacity: a, child: c),
                ),
                child: on
                    ? Container(
                        key: const ValueKey(1),
                        width: 26,
                        height: 26,
                        margin: const EdgeInsets.only(left: 4, right: 4),
                        decoration: ShapeDecoration(
                          color: t.accent,
                          shape: squircle(10),
                        ),
                        child: Icon(
                          LucideIcons.check,
                          size: 16,
                          color: t.onAccent,
                        ),
                      )
                    : const SizedBox(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.on,
    required this.onChanged,
  });
  final IconData icon;
  final String title, subtitle;
  final bool on;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => ChoiceTile(
    leading: Icon(
      icon,
      size: 20,
      color: on ? context.tones.accent : context.tones.muted,
    ),
    title: title,
    subtitle: subtitle,
    trailing: Switch(value: on, onChanged: onChanged),
    onTap: () => onChanged(!on),
  );
}

/// The agents: only the chosen one says its name.
class _Rail extends StatelessWidget {
  const _Rail({required this.at, required this.items, required this.onPick});
  final String at;
  final List<({String id, String name, String icon})> items;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Container(
      height: 52,
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(color: t.tile, shape: squircle(20)),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(4),
        children: [
          for (final a in items)
            Tap(
              label: a.name,
              onTap: () => onPick(a.id),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                padding: EdgeInsets.symmetric(horizontal: a.id == at ? 15 : 14),
                decoration: ShapeDecoration(
                  color: a.id == at ? t.raise : t.raise.withValues(alpha: 0),
                  shape: squircle(16),
                ),
                child: Row(
                  children: [
                    a.id.isEmpty
                        ? Icon(
                            Icons.star_rounded,
                            size: 21,
                            color: a.id == at ? t.warn : t.muted,
                          )
                        : Opacity(
                            opacity: a.id == at ? 1 : 0.65,
                            child: AgentIcon(a.icon, size: 19),
                          ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      child: a.id == at
                          ? Padding(
                              padding: const EdgeInsets.only(left: 9),
                              child: Text(
                                a.name,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            )
                          : const SizedBox(),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// How hard it thinks: a knob that snaps from level to level.
class EffortSlider extends StatefulWidget {
  const EffortSlider({
    super.key,
    required this.model,
    required this.at,
    required this.onPick,
  });
  final ModelRow model;
  final String at;
  final ValueChanged<String> onPick;
  @override
  State<EffortSlider> createState() => _EffortSliderState();
}

class _EffortSliderState extends State<EffortSlider> {
  int? _held;

  /// "Default" is a level of its own only where the agent doesn't tell which one it is.
  List<(String, String)> get _levels {
    final l = widget.model.efforts;
    final own = widget.model.usual;
    return own != 'default' && l.any((e) => e.$1 == own)
        ? [
            for (final e in l)
              if (e.$1 != 'default') e,
          ]
        : l;
  }

  int get _index {
    final l = _levels, at = widget.at;
    var i = l.indexWhere((e) => e.$1 == at);
    if (i < 0) i = l.indexWhere((e) => e.$1 == widget.model.usual);
    return i < 0 ? 0 : i;
  }

  void _move(double x, double wide) {
    final n = _levels.length;
    final i = (x / wide * n).floor().clamp(0, n - 1);
    if (i == _held) return;
    HapticFeedback.selectionClick();
    setState(() => _held = i);
  }

  void _drop() {
    final i = _held;
    setState(() => _held = null);
    if (i == null || i == _index) return;
    final e = _levels[i].$1;
    widget.onPick(e == widget.model.usual ? 'default' : e);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones, l = _levels, at = _held ?? _index;
    final own = l.indexWhere((e) => e.$1 == widget.model.usual);
    return Semantics(
      slider: true,
      label: 'Effort',
      value: l[at].$2,
      increasedValue: at + 1 < l.length ? l[at + 1].$2 : null,
      decreasedValue: at > 0 ? l[at - 1].$2 : null,
      onIncrease: at + 1 < l.length ? () => widget.onPick(l[at + 1].$1) : null,
      onDecrease: at > 0 ? () => widget.onPick(l[at - 1].$1) : null,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
        decoration: ShapeDecoration(color: t.tile, shape: squircle(24)),
        child: Column(
          children: [
            Row(
              children: [
                const Text(
                  'Effort',
                  style: TextStyle(
                    fontSize: 16,
                    letterSpacing: -0.1,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                if (at == own && l[at].$1 != 'default')
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      'Default',
                      style: TextStyle(fontSize: 13.5, color: t.dim),
                    ),
                  ),
                Text(
                  l[at].$1 == 'none' ? 'Off' : l[at].$2,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: t.accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth, step = wide / l.length;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => _move(d.localPosition.dx, wide),
                  onTapUp: (_) => _drop(),
                  onHorizontalDragStart: (d) => _move(d.localPosition.dx, wide),
                  onHorizontalDragUpdate: (d) =>
                      _move(d.localPosition.dx, wide),
                  onHorizontalDragEnd: (_) => _drop(),
                  onHorizontalDragCancel: () => setState(() => _held = null),
                  child: SizedBox(
                    height: 40,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: t.text.withValues(alpha: t.dark ? 0.08 : 0.06),
                        shape: squircle(15),
                      ),
                      child: Stack(
                        children: [
                          AnimatedPositioned(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: step * (at + 1),
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                color: t.accent.withValues(
                                  alpha: t.dark ? 0.32 : 0.24,
                                ),
                                shape: squircle(15),
                              ),
                            ),
                          ),
                          for (var i = 0; i < l.length; i++)
                            Positioned(
                              left: step * i + step / 2 - 2.5,
                              top: 17.5,
                              child: Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: (i <= at ? t.accent : t.text)
                                      .withValues(alpha: i <= at ? 0.6 : 0.22),
                                ),
                              ),
                            ),
                          AnimatedPositioned(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            left: step * at + 4,
                            top: 4,
                            bottom: 4,
                            width: step - 8,
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                color: t.accent,
                                shape: squircle(12),
                                shadows: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.16),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text('Faster', style: TextStyle(fontSize: 12.5, color: t.dim)),
                const Spacer(),
                Text('Smarter', style: TextStyle(fontSize: 12.5, color: t.dim)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
