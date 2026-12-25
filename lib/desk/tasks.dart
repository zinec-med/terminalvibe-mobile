import 'package:material_ui/material_ui.dart';

import '../screens/preview.dart' show openPreview;
import 'kit.dart';

/// What runs in the desktop's terminals, and which servers listen.
class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key, required this.session});
  final Session session;
  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  String _tab = 'tasks', _sort = 'cpu';
  final _find = TextEditingController();
  Session get s => widget.session;

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  Future<void> _end(Json task, Future<void> Function() again) async {
    if (!await confirm(
          context,
          title: 'End ${task['name']}?',
          text: 'It is stopped on the desktop, with all it started.',
          action: 'End task',
          danger: true,
        ) ||
        !mounted) {
      return;
    }
    await attempt(context, () => s.far.run('tasks:end', [task['key']]));
    await again();
  }

  Future<void> _kill(Json server, Future<void> Function() again) async {
    if (!await confirm(
          context,
          title: 'Stop port ${server['port']}?',
          text: '${server['process']} is ended on the desktop.',
          action: 'Stop',
          danger: true,
        ) ||
        !mounted) {
      return;
    }
    await attempt(context, () => s.far.run('servers:kill', [server]));
    await again();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return DeskPage(
      title: 'Tasks and servers',
      children: [
        Segments(
          items: const [('tasks', 'Tasks'), ('servers', 'Servers')],
          at: _tab,
          onPick: (v) => setState(() => _tab = v),
        ),
        if (_tab == 'tasks')
          Loader(
            key: const ValueKey('tasks'),
            every: const Duration(seconds: 2),
            load: () async => await s.far.run('tasks:list') as Json,
            builder: (context, v, again) {
              final sys = v['system'] as Json? ?? const {};
              final q = _find.text.toLowerCase();
              final all = rows(v['tasks']);
              final l =
                  [
                    for (final x in all)
                      if ('${x['name']} ${x['command']}'.toLowerCase().contains(
                        q,
                      ))
                        x,
                  ]..sort(
                    (a, b) => _sort == 'name'
                        ? '${a['name']}'.compareTo('${b['name']}')
                        : ((b[_sort] ?? 0) as num).compareTo(
                            (a[_sort] ?? 0) as num,
                          ),
                  );
              final used = (sys['memUsed'] ?? 0) as num;
              final total = (sys['memTotal'] ?? 1) as num;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 6, 22, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: _Gauge(
                            name: 'of the processor',
                            value: '${((sys['cpu'] ?? 0) as num).round()}%',
                            part: ((sys['cpu'] ?? 0) as num) / 100,
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: _Gauge(
                            name: 'of memory',
                            value: size(used),
                            part: used / (total == 0 ? 1 : total),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SectionTitle(
                    all.length == 1 ? '1 task' : '${all.length} tasks',
                    trailing: Tap(
                      onTap: () => setState(
                        () => _sort = switch (_sort) {
                          'cpu' => 'mem',
                          'mem' => 'name',
                          _ => 'cpu',
                        },
                      ),
                      child: Text(switch (_sort) {
                        'cpu' => 'By processor',
                        'mem' => 'By memory',
                        _ => 'By name',
                      }, style: TextStyle(fontSize: 13.5, color: t.accent)),
                    ),
                  ),
                  if (all.length > 6)
                    SearchField(
                      controller: _find,
                      hint: 'Find a task',
                      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      onChanged: (_) => setState(() {}),
                    ),
                  if (l.isEmpty)
                    const Blank(
                      icon: LucideIcons.cpu,
                      title: 'Nothing runs in the terminals',
                    )
                  else
                    Group(
                      children: [
                        for (final x in l)
                          Line(
                            leading: AgentIcon(
                              '${x['name']}',
                              size: 19,
                              or: LucideIcons.squareTerminal,
                            ),
                            title: '${x['name']}',
                            subtitle: '${x['command']}',
                            trailing: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '${((x['cpu'] ?? 0) as num).toStringAsFixed(0)}%',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                Text(
                                  size((x['mem'] ?? 0) as num),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: t.dim,
                                  ),
                                ),
                              ],
                            ),
                            onTap: () => showActions(
                              context,
                              '${x['name']}',
                              [
                                for (final p in rows(x['ports']))
                                  (
                                    LucideIcons.globe,
                                    'Open port ${p['port']}',
                                    () =>
                                        openPreview(context, s, '${p['url']}'),
                                  ),
                                (
                                  LucideIcons.copy,
                                  'Copy command',
                                  () => copy(context, '${x['command']}'),
                                ),
                                if (x['self'] != true)
                                  (
                                    LucideIcons.circleStop,
                                    'End task',
                                    () => _end(x, again),
                                  ),
                              ],
                              danger: const {'End task'},
                            ),
                          ),
                      ],
                    ),
                ],
              );
            },
          )
        else
          Loader(
            key: const ValueKey('servers'),
            every: const Duration(seconds: 4),
            load: () async => rows(await s.far.run('servers:list')),
            builder: (context, l, again) => l.isEmpty
                ? const Blank(
                    icon: LucideIcons.server,
                    title: 'No server is running',
                    text:
                        'What listens on a port of the desktop shows up here.',
                  )
                : Group(
                    children: [
                      for (final x in l)
                        Line(
                          icon: LucideIcons.server,
                          title: '${x['process']}  :${x['port']}',
                          subtitle: '${x['url']}',
                          onTap: () => openPreview(context, s, '${x['url']}'),
                          trailing: IconBtn(
                            LucideIcons.circleStop,
                            label: 'Stop',
                            color: t.bad,
                            onTap: () => _kill(x, again),
                          ),
                        ),
                    ],
                  ),
          ),
      ],
    );
  }
}

class _Gauge extends StatelessWidget {
  const _Gauge({required this.name, required this.value, required this.part});
  final String name, value;
  final double part;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 34,
            height: 1.1,
            letterSpacing: -1.4,
            fontWeight: FontWeight.w500,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 3),
        Text(name, style: TextStyle(fontSize: 13.5, color: t.muted)),
        const SizedBox(height: 12),
        Meter(part),
      ],
    );
  }
}

/// How full something is. It warns when little is left.
class Meter extends StatelessWidget {
  const Meter(this.part, {super.key, this.even});
  final double part;

  /// Where it would be if it was used evenly.
  final double? even;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, p = part.isNaN ? 0.0 : part.clamp(0.0, 1.0);
    final ink = p >= 0.9
        ? t.bad
        : p >= 0.75
        ? t.warn
        : t.accent;
    return SizedBox(
      height: 8,
      child: LayoutBuilder(
        builder: (_, box) => Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              decoration: ShapeDecoration(
                color: ink.withValues(alpha: 0.18),
                shape: squircle(4),
              ),
            ),
            Container(
              width: p == 0 ? 0 : (box.maxWidth * p).clamp(8, box.maxWidth),
              decoration: ShapeDecoration(color: ink, shape: squircle(4)),
            ),
            if (even case final e? when e > 0.02 && e < 0.98)
              Positioned(
                left: box.maxWidth * e - 1,
                top: -3,
                bottom: -3,
                width: 2,
                child: ColoredBox(color: t.text.withValues(alpha: 0.55)),
              ),
          ],
        ),
      ),
    );
  }
}
