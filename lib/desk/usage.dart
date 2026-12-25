import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'kit.dart';
import 'tasks.dart' show Meter;

/// The names the desktop has for its agents.
const _names = {
  'claude': 'Claude Code',
  'codex': 'Codex',
  'antigravity': 'Antigravity',
  'opencode': 'OpenCode',
};
String agentName(String id) => _names[id] ?? id;

String short(num n) => n >= 1e9
    ? '${(n / 1e9).toStringAsFixed(2)}B'
    : n >= 1e6
    ? '${(n / 1e6).toStringAsFixed(1)}M'
    : n >= 1e3
    ? '${(n / 1e3).toStringAsFixed(1)}K'
    : '${n.round()}';
String dollars(num n) {
  if (n > 0 && n < 0.005) return '<\$0.01';
  final [a, b] = n.toStringAsFixed(2).split('.');
  return '\$${a.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')}.$b';
}

String _left(int ms) {
  final m = math.max(0, (ms / 60000).round());
  final d = m ~/ 1440, h = m % 1440 ~/ 60;
  return d > 0
      ? '${d}d ${h}h'
      : h > 0
      ? '${h}h ${m % 60}m'
      : '${m}m';
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
String _day(DateTime d) => '${_months[d.month - 1]} ${d.day}';

/// What the plans have left, and what was used.
class UsageScreen extends StatefulWidget {
  const UsageScreen({super.key, required this.session});
  final Session session;
  @override
  State<UsageScreen> createState() => _UsageScreenState();
}

class _UsageScreenState extends State<UsageScreen> {
  String _tab = 'limits', _range = '30', _who = 'all', _by = 'model';
  bool _fresh = false;
  int _n = 0;
  Session get s => widget.session;

  Future<(Json, bool, bool)> _limits() async {
    final [v, set] = await Future.wait([
      s.far.run('usage:limits', [_fresh]),
      s.far.ask('settings'),
    ]);
    _fresh = false;
    Object? value(String key) {
      for (final c in rows(set)) {
        for (final g in rows(c['groups'])) {
          for (final r in rows(g['rows'])) {
            if (r['key'] == key) return r['value'];
          }
        }
      }
      return null;
    }

    return (
      v is Json ? v : <String, dynamic>{},
      value('thread.usageDisplay') == 'remaining',
      value('streamer.enabled') == true && value('streamer.emails') == true,
    );
  }

  Future<Json> _stats() async {
    final v = await s.far.run('usage:stats', [
      {'range': int.tryParse(_range) ?? _range, 'env': 'all', 'provider': _who},
      _fresh,
    ]);
    _fresh = false;
    return v as Json;
  }

  Future<void> _again() async => setState(() {
    _fresh = true;
    _n++;
  });

  @override
  Widget build(BuildContext context) => DeskPage(
    title: 'Usage',
    onRefresh: _again,
    children: [
      Segments(
        items: const [
          ('limits', 'Limits'),
          ('cost', 'Cost'),
          ('tokens', 'Tokens'),
        ],
        at: _tab,
        onPick: (v) => setState(() => _tab = v),
      ),
      if (_tab == 'limits')
        Loader(
          key: ValueKey('limits$_n'),
          load: _limits,
          builder: (context, v, _) => _plans(v.$1, left: v.$2, hide: v.$3),
        )
      else ...[
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            children: [
              for (final (i, (id, name)) in const [
                ('24h', 'Past 24h'),
                ('7', '7 days'),
                ('30', '30 days'),
                ('90', '90 days'),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Pill(
                  label: name,
                  on: _range == id,
                  onTap: () => setState(() => _range = id),
                ),
              ],
            ],
          ),
        ),
        Loader(
          key: ValueKey('$_range$_who$_n'),
          load: _stats,
          builder: (context, v, _) => _used(v),
        ),
      ],
    ],
  );

  Widget _plans(Json v, {required bool left, required bool hide}) {
    final t = context.tones, now = DateTime.now().millisecondsSinceEpoch;
    final all = [
      for (final e in v.entries)
        if (e.value is Json) (e.key, e.value as Json),
    ];
    if (all.isEmpty) {
      return const Blank(
        icon: LucideIcons.gauge,
        title: 'No limits to show',
        text: 'Claude Code, Codex and Antigravity tell them when they are signed in with a plan on the desktop.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (id, u) in all)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            padding: const EdgeInsets.all(18),
            decoration: raised(t, 24, lift: 0.4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    AgentIcon(id, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            agentName(id),
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if ('${u['email'] ?? ''}'.isNotEmpty && !hide)
                            Text(
                              '${u['email']}',
                              style: TextStyle(fontSize: 13, color: t.dim),
                            ),
                        ],
                      ),
                    ),
                    if (u['plan'] is String)
                      Tag(
                        '${u['plan']}'.replaceFirstMapped(
                          RegExp('^.'),
                          (m) => m[0]!.toUpperCase(),
                        ),
                      ),
                  ],
                ),
                for (final w in rows(u['windows']))
                  () {
                    final used = ((w['used'] ?? 0) as num).clamp(0, 100) + 0.0;
                    final at = w['resetsAt'], mins = w['mins'];
                    final even = at is num && mins is num && mins > 0
                        ? 1 - (at - now) / (mins * 60000)
                        : null;
                    return Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${w['label']}',
                                  style: const TextStyle(fontSize: 14.5),
                                ),
                              ),
                              Text(
                                '${(left ? 100 - used : used).round()}% ${left ? 'left' : 'used'}',
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 11),
                          Meter(used / 100, even: even),
                          if (at is num) ...[
                            const SizedBox(height: 9),
                            Text(
                              'Resets in ${_left(at.toInt() - now)}'
                              '${even == null
                                  ? ''
                                  : used / 100 > even + 0.02
                                  ? ', used faster than evenly'
                                  : ''}',
                              style: TextStyle(fontSize: 13, color: t.dim),
                            ),
                          ],
                        ],
                      ),
                    );
                  }(),
              ],
            ),
          ),
      ],
    );
  }

  Widget _used(Json v) {
    final t = context.tones, cost = _tab == 'cost';
    final key = cost ? 'cost' : 'tokens';
    String told(num n) => cost ? dollars(n) : short(n);
    final total = v['totals'] as Json;
    num of(Json x, [String? k]) => (x[k ?? key] ?? 0) as num;
    final providers = rows(v['providers']);
    if (of(total, 'tokens') == 0 && _who == 'all') {
      return const Blank(
        icon: LucideIcons.chartColumn,
        title: 'Nothing used in this time',
        text: 'It is counted from the agents’ own records on the desktop.',
      );
    }
    final hourly = v['hourly'] == true;
    final buckets = [
      for (final b in rows(v['buckets']))
        (
          DateTime.fromMillisecondsSinceEpoch((b['t'] as num).toInt()),
          {
            for (final e in (b['byProvider'] as Json).entries)
              e.key: of(e.value as Json),
          },
        ),
    ];
    final models = [...rows(v['models'])]
      ..sort((a, b) => of(b).compareTo(of(a)));
    final days = rows(v['days']);
    final most = _by == 'model'
        ? models.fold<num>(0, (m, x) => math.max(m, of(x)))
        : days.fold<num>(0, (m, x) => math.max(m, of(x)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 12),
          child: UsageBars(
            total: told(of(total)),
            note: cost
                ? 'What it would cost over the API'
                : '${of(total, 'sessions')} sessions',
            bars: buckets,
            hourly: hourly,
            told: told,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: _Facts([
            if (cost) ...[
              ('Input', dollars(of(total, 'costInput'))),
              ('Output', dollars(of(total, 'costOutput'))),
              (
                'Cache',
                dollars(
                  of(total, 'costCacheRead') + of(total, 'costCacheWrite'),
                ),
              ),
              ('Saved by the cache', dollars(of(total, 'savings'))),
            ] else ...[
              ('Input', short(of(total, 'input'))),
              ('Output', short(of(total, 'output'))),
              ('Cache read', short(of(total, 'cacheRead'))),
              ('Cache written', short(of(total, 'cacheWrite'))),
            ],
          ]),
        ),
        if (providers.length > 1 || _who != 'all') ...[
          const SectionTitle('Agents'),
          Group(
            children: [
              if (_who != 'all')
                Line(
                  icon: LucideIcons.x,
                  title: 'Show all agents',
                  onTap: () => setState(() => _who = 'all'),
                ),
              for (final p in providers)
                Line(
                  leading: AgentIcon('${p['id']}', size: 19),
                  title: agentName('${p['id']}'),
                  subtitle: '${p['sessions']} sessions',
                  check: _who == p['id'],
                  trailing: Text(told(of(p)), style: _figure),
                  onTap: () => setState(
                    () => _who = _who == p['id'] ? 'all' : '${p['id']}',
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        Segments(
          items: const [('model', 'By model'), ('day', 'By day')],
          at: _by,
          onPick: (v) => setState(() => _by = v),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
          decoration: raised(t, 24, lift: 0.4),
          child: Column(
            children: [
              if (_by == 'model')
                for (final m in models)
                  _Share(
                    icon: AgentIcon('${m['provider']}', size: 16),
                    name: '${m['model']}',
                    value: cost && m['priced'] != true
                        ? 'No price known'
                        : told(of(m)),
                    part: most == 0 ? 0 : of(m) / most,
                  )
              else
                for (final d in days)
                  _Share(
                    name: _day(DateTime.parse('${d['day']}')),
                    value: told(of(d)),
                    part: most == 0 ? 0 : of(d) / most,
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

const _figure = TextStyle(
  fontSize: 14.5,
  fontWeight: FontWeight.w600,
  fontFeatures: [FontFeature.tabularFigures()],
);

class _Facts extends StatelessWidget {
  const _Facts(this.l);
  final List<(String, String)> l;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Column(
      children: [
        for (final (i, (name, value)) in l.indexed)
          Container(
            height: 42,
            decoration: i == l.length - 1
                ? null
                : BoxDecoration(
                    border: Border(bottom: BorderSide(color: t.line)),
                  ),
            child: Row(
              children: [
                Expanded(
                  child: Text(name, style: TextStyle(color: t.muted)),
                ),
                Text(value, style: _figure),
              ],
            ),
          ),
      ],
    );
  }
}

class _Share extends StatelessWidget {
  const _Share({
    this.icon,
    required this.name,
    required this.value,
    required this.part,
  });
  final Widget? icon;
  final String name, value;
  final double part;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          Row(
            children: [
              if (icon != null) ...[icon!, const SizedBox(width: 10)],
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14.5),
                ),
              ),
              const SizedBox(width: 10),
              Text(value, style: _figure),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (_, box) => Align(
              alignment: Alignment.centerLeft,
              child: Container(
                height: 6,
                width: part <= 0 ? 0 : math.max(6, box.maxWidth * part),
                decoration: ShapeDecoration(
                  color: t.accent,
                  shape: squircle(3),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One bar an hour or a day. A finger on it says how much that was, and whose.
class UsageBars extends StatefulWidget {
  const UsageBars({
    super.key,
    required this.total,
    required this.note,
    required this.bars,
    required this.hourly,
    required this.told,
  });
  final String total, note;
  final List<(DateTime, Map<String, num>)> bars;
  final bool hourly;
  final String Function(num) told;
  @override
  State<UsageBars> createState() => _UsageBarsState();
}

class _UsageBarsState extends State<UsageBars> {
  int? _at;

  String _name(DateTime d) => widget.hourly
      ? '${'${d.hour}'.padLeft(2, '0')}:${'${d.minute}'.padLeft(2, '0')}'
      : _day(d);

  @override
  Widget build(BuildContext context) {
    final t = context.tones, l = widget.bars;
    final at = _at != null && _at! < l.length ? _at : null;
    num sum(Map<String, num> m) => m.values.fold(0, (a, b) => a + b);
    final values = [for (final (_, m) in l) sum(m).toDouble()];
    final top = _round(values.fold(0, math.max));
    final parts = at == null
        ? const <MapEntry<String, num>>[]
        : (l[at].$2.entries.where((e) => e.value > 0).toList()
            ..sort((a, b) => b.value.compareTo(a.value)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          at == null ? widget.total : widget.told(values[at]),
          style: const TextStyle(
            fontSize: 44,
            height: 1.1,
            letterSpacing: -2,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          at == null
              ? widget.note
              : [
                  _name(l[at].$1),
                  if (parts.length > 1)
                    for (final e in parts)
                      '${agentName(e.key)} ${widget.told(e.value)}',
                ].join('  ·  '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13.5, color: t.muted),
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (_, box) {
            void touch(Offset p) {
              if (l.isEmpty) return;
              final i = (p.dx / box.maxWidth * l.length).floor().clamp(
                0,
                l.length - 1,
              );
              if (i == _at) return;
              HapticFeedback.selectionClick();
              setState(() => _at = i);
            }

            void leave() => setState(() => _at = null);
            return Semantics(
              label: 'Chart of ${l.length} bars. The list below has the same.',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => touch(d.localPosition),
                onHorizontalDragStart: (d) => touch(d.localPosition),
                onHorizontalDragUpdate: (d) => touch(d.localPosition),
                onHorizontalDragEnd: (_) => leave(),
                child: CustomPaint(
                  size: Size(box.maxWidth, 150),
                  painter: _Bars(
                    values,
                    top,
                    at,
                    t,
                    widget.told(top),
                    widget.told(top / 2),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        if (l.isNotEmpty)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final i in {0, l.length ~/ 2, l.length - 1})
                Text(
                  _name(l[i].$1),
                  style: TextStyle(fontSize: 12, color: t.dim),
                ),
            ],
          ),
      ],
    );
  }

  /// The next round number above.
  static double _round(double v) {
    if (v <= 0) return 1;
    final p = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
    return [1, 2, 2.5, 5, 10].map((k) => k * p).firstWhere((x) => x >= v);
  }
}

class _Bars extends CustomPainter {
  _Bars(this.values, this.top, this.at, this.t, this.high, this.mid);
  final List<double> values;
  final double top;
  final int? at;
  final Tones t;
  final String high, mid;
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = t.line
      ..strokeWidth = 1;
    for (final (y, name) in [(0.5, high), (size.height / 2, mid)]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
      final p = TextPainter(
        text: TextSpan(
          text: name,
          style: TextStyle(fontFamily: 'Geist', fontSize: 11, color: t.dim),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      p.paint(canvas, Offset(0, y + 3));
      p.dispose();
    }
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      line,
    );
    if (values.isEmpty) return;
    final step = size.width / values.length;
    final wide = math.max(1.5, math.min(step - 2, 22.0));
    for (final (i, v) in values.indexed) {
      if (v <= 0) continue;
      final h = math.max(2.0, v / top * size.height);
      final r = Radius.circular(math.min(4, wide / 2));
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          step * i + (step - wide) / 2,
          size.height - h,
          step * i + (step + wide) / 2,
          size.height,
          topLeft: r,
          topRight: r,
        ),
        Paint()
          ..color = at == null || at == i
              ? t.accent
              : t.accent.withValues(alpha: 0.35),
      );
    }
  }

  @override
  bool shouldRepaint(_Bars old) =>
      old.values != values || old.at != at || old.t != t;
}
