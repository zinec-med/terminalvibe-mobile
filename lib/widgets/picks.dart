import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../session.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';
import 'common.dart';

/// How much an agent may do without asking.
(IconData, Color) accessLook(Tones t, String access) {
  final a = access.toLowerCase();
  if (a.contains('bypass') || a.contains('full') || a.contains('danger')) {
    return (LucideIcons.shieldOff, t.bad);
  }
  if (a.contains('plan') || a.contains('read')) {
    return (LucideIcons.listTodo, t.palette[4]);
  }
  if (a.contains('auto') || a.contains('edit')) {
    return (LucideIcons.shieldCheck, t.good);
  }
  return (LucideIcons.shieldQuestionMark, t.muted);
}

String effortName(String e) => switch (e) {
  'xhigh' => 'Extra High',
  '' => '',
  _ => e[0].toUpperCase() + e.substring(1),
};

Future<void> showModels(BuildContext context, Session s, String thread) =>
    showSheet<void>(
      context,
      tall: true,
      (_) => _Picks(session: s, thread: thread, models: true),
    );

Future<void> showAccess(BuildContext context, Session s, String thread) =>
    showSheet<void>(
      context,
      (_) => _Picks(session: s, thread: thread, models: false),
    );

class _Picks extends StatefulWidget {
  const _Picks({
    required this.session,
    required this.thread,
    required this.models,
  });
  final Session session;
  final String thread;
  final bool models;
  @override
  State<_Picks> createState() => _PicksState();
}

class _PicksState extends State<_Picks> {
  late final _store = widget.session.open(widget.thread);
  List<AgentInfo>? _agents;
  final _full = <String, AgentInfo>{};
  String? _error;

  /// Chosen here, until the desktop says so itself.
  String? _harness, _model, _effort, _access;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    widget.session.leave(widget.thread);
    super.dispose();
  }

  Picks? get _now => _store.head?.picks;
  String get _agent => _harness ?? _now?.harness ?? '';

  Future<void> _load() async {
    try {
      final l = await widget.session.desktop.agents(thread: widget.thread);
      if (mounted) setState(() => _agents = l);
      await _models(_agent);
    } catch (e) {
      if (mounted) setState(() => _error = told(e));
    }
  }

  /// Which models an agent has takes the desktop a while: only of the one that is looked at.
  Future<void> _models(String harness) async {
    if (harness.isEmpty || _full.containsKey(harness)) return;
    final l = await widget.session.desktop.agents(
      thread: widget.thread,
      harness: harness,
    );
    if (!mounted) return;
    setState(() {
      for (final a in l) {
        if (a.id == harness) _full[harness] = a;
      }
    });
  }

  Future<void> _set({
    String? harness,
    String? model,
    String? effort,
    String? access,
  }) async {
    HapticFeedback.selectionClick();
    setState(() {
      if (harness != null) {
        _harness = harness;
        _model = _effort = _access = null;
      }
      _model = model ?? _model;
      _effort = effort ?? _effort;
      _access = access ?? _access;
    });
    await attempt(context, () async {
      await widget.session.desktop.setPicks(
        thread: widget.thread,
        harness: harness,
        model: model,
        effort: effort,
        access: access,
      );
      widget.session.desktop.refresh();
      if (harness != null) await _models(harness);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final t = context.tones, now = _now;
      final agent =
          _full[_agent] ?? _agents?.where((a) => a.id == _agent).firstOrNull;
      if (_error != null) {
        return SizedBox(
          height: 240,
          child: Blank(icon: LucideIcons.wifiOff, title: _error!),
        );
      }
      if (now == null || agent == null) {
        return const SizedBox(
          height: 200,
          child: Center(child: Pulse(size: 24)),
        );
      }
      final other = _harness != null && _harness != now.harness;
      if (!widget.models) {
        final at = _access ?? now.access;
        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 10),
          children: [
            const SheetTitle('What it may do'),
            for (final a in agent.access)
              () {
                final (icon, color) = accessLook(t, a.id);
                return Line(
                  inset: 20,
                  leading: Icon(icon, size: 19, color: color),
                  title: a.name,
                  subtitle: _means(a.id),
                  check: a.id == at,
                  onTap: () {
                    _set(access: a.id);
                    Navigator.pop(context);
                  },
                );
              }(),
          ],
        );
      }
      final at = _model ?? (other ? '' : now.model);
      final model =
          agent.models.where((m) => m.id == at).firstOrNull ??
          (other ? agent.models.firstOrNull : null);
      final efforts = model?.efforts ?? const <Choice>[];
      final effort =
          _effort ??
          (_model != null || other ? model?.defaultEffort : now.effort) ??
          '';
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 10),
        children: [
          const SheetTitle('Model'),
          if ((_agents?.length ?? 0) > 1)
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                children: [
                  for (final a in _agents!)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Pill(
                        leading: AgentIcon(a.icon, size: 16),
                        label: a.name,
                        on: a.id == _agent,
                        onTap: () => _set(harness: a.id),
                      ),
                    ),
                ],
              ),
            ),
          if (efforts.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
              child: _Efforts(
                efforts: efforts,
                at: effort,
                onPick: (e) => _set(effort: e),
              ),
            ),
          if (agent.models.isEmpty)
            const Padding(
              padding: EdgeInsets.all(30),
              child: Center(child: Pulse(size: 22)),
            ),
          for (final m in agent.models)
            Line(
              inset: 20,
              title: m.name,
              check: m.id == model?.id,
              onTap: () => _set(model: m.id),
            ),
        ],
      );
    },
  );

  static String _means(String id) => switch (id) {
    'default' => 'Asks before it changes files or runs commands',
    'auto' => 'Decides by itself what is safe, and asks for the rest',
    'acceptEdits' => 'Edits files, and asks before commands',
    'plan' => 'Reads and plans, but changes nothing',
    'bypassPermissions' => 'Never asks. It can do all that you can',
    _ => '',
  };
}

/// How long it thinks, from short to long.
class _Efforts extends StatelessWidget {
  const _Efforts({
    required this.efforts,
    required this.at,
    required this.onPick,
  });
  final List<Choice> efforts;
  final String at;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: ShapeDecoration(color: t.back, shape: squircle(16)),
      child: Row(
        children: [
          for (final e in efforts)
            Expanded(
              child: Tap(
                onTap: () => onPick(e.id),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 38,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: e.id == at ? t.hover : t.hover.withValues(alpha: 0),
                    shape: squircle(13),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        e.name == 'Extra High' ? 'X-High' : e.name,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: e.id == at ? t.text : t.dim,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
