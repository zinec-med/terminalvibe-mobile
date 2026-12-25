import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'agents.dart';
import 'far.dart';
import 'files.dart';
import 'kit.dart';
import 'live.dart';
import 'more.dart';

/// All settings of the desktop, with its own words for them.
class OptionsScreen extends StatefulWidget {
  const OptionsScreen({super.key, required this.session, this.at});
  final Session session;

  /// One category only.
  final String? at;
  @override
  State<OptionsScreen> createState() => _OptionsScreenState();
}

class _OptionsScreenState extends State<OptionsScreen> {
  final _find = TextEditingController();
  Session get s => widget.session;

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  void _page(String id) => push(context, switch (id) {
    'themes' => ThemesScreen(session: s),
    'ssh' => HostsScreen(session: s),
    'shortcuts' => CommandsScreen(session: s),
    'skills' => SkillsScreen(session: s),
    'providers' => AgentsScreen(session: s),
    'phone' => PhoneScreen(session: s),
    _ => CliScreen(session: s),
  });

  static const _pages = {
    'themes': 'Themes',
    'ssh': 'SSH hosts',
    'shortcuts': 'Keyboard shortcuts',
    'skills': 'Skills',
    'providers': 'Agents',
    'phone': 'Phone app',
    'cli': 'Command line',
  };

  @override
  Widget build(BuildContext context) => Loader(
    load: () async => rows(await s.far.ask('settings')),
    builder: (context, l, again) {
      final t = context.tones, q = _find.text.trim().toLowerCase();
      final one = widget.at == null
          ? null
          : l.where((c) => c['id'] == widget.at).firstOrNull;
      if (one != null) {
        return DeskPage(
          title: '${one['name']}',
          subtitle: 'On ${s.name}',
          onRefresh: again,
          children: [for (final g in rows(one['groups'])) ..._group(g, again)],
        );
      }
      final hits = [
        if (q.isNotEmpty)
          for (final c in l)
            for (final g in rows(c['groups']))
              for (final r in rows(g['rows']))
                if ('${r['name']} ${r['note']} ${r['find']} ${g['head']}'
                    .toLowerCase()
                    .contains(q))
                  r,
      ];
      return DeskPage(
        title: 'Desktop settings',
        subtitle: s.name,
        onRefresh: again,
        children: [
          SearchField(
            controller: _find,
            hint: 'Find a setting',
            onChanged: (_) => setState(() {}),
          ),
          if (q.isEmpty)
            Group(
              color: t.surface,
              children: [
                for (final c in l)
                  Line(
                    title: '${c['name']}',
                    subtitle: [
                      for (final h in {
                        for (final g in rows(c['groups'])) '${g['head']}',
                      })
                        if (h != c['name']) h,
                    ].join(', '),
                    chevron: true,
                    onTap: () => push(
                      context,
                      OptionsScreen(session: s, at: '${c['id']}'),
                    ),
                  ),
              ],
            )
          else if (hits.isEmpty)
            const Blank(title: 'No such setting')
          else
            Group(
              color: t.surface,
              children: [for (final r in hits) _row(r, again)],
            ),
        ],
      );
    },
  );

  List<Widget> _group(Json g, Future<void> Function() again) => [
    // A page of the same name needs no heading.
    if (rows(g['rows']).isEmpty &&
        words(g['pages']).every((p) => _pages[p] == g['head']))
      const SizedBox(height: 14)
    else
      SectionTitle('${g['head']}'),
    Group(
      children: [
        for (final r in rows(g['rows']))
          // What hangs on another setting is there when that is on.
          if (r['there'] != false) _row(r, again),
        for (final p in words(g['pages']))
          if (_pages[p] case final name?)
            Line(title: name, chevron: true, onTap: () => _page(p)),
      ],
    ),
  ];

  Future<void> _set(Json r, Object? v, Future<void> Function() again) async {
    setState(() => r['value'] = v);
    await attempt(context, () => s.far.ask('set', [r['key'], v]));
    await again();
  }

  Widget _row(Json r, Future<void> Function() again) {
    final t = context.tones, name = '${r['name']}';
    final note = '${r['note'] ?? ''}', value = r['value'];
    switch (r['kind']) {
      case 'switch':
        return Line(
          title: name,
          subtitle: note,
          trailing: Switch(
            value: value == true,
            onChanged: (v) => _set(r, v, again),
          ),
          onTap: () => _set(r, value != true, again),
        );
      case 'pick' || 'back':
        final l = rows(r['options']);
        final at = l.where((o) => '${o['id']}' == '$value').firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Line(
              title: name,
              subtitle: note,
              trailing: _value(at == null ? '$value' : '${at['name']}'),
              onTap: () async {
                final v = await _pick(name, l, value);
                if (v != null) await _set(r, v.$1, again);
              },
            ),
            if (r['kind'] == 'back' && value == 'global')
              ..._picture(r, 'back', 'backgroundOpacity', again),
            if (r['kind'] == 'back' && (value == 'tab' || value == 'workspace'))
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                child: Text(
                  'Each has its picture in its own menu, under Workspaces.',
                  style: TextStyle(fontSize: 13, color: t.dim),
                ),
              ),
          ],
        );
      case 'chat-back':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Line(title: name, subtitle: note, trailing: const SizedBox()),
            ..._picture(r, 'chat-back', 'chatBackgroundOpacity', again),
          ],
        );
      case 'slide':
        return _Slide(
          name: name,
          note: note,
          value: (value as num).toDouble(),
          min: (r['min'] as num).toDouble(),
          max: (r['max'] as num).toDouble(),
          step: (r['step'] as num).toDouble(),
          onDone: (v) => _set(r, v == v.roundToDouble() ? v.round() : v, again),
        );
      case 'folder':
        return Line(
          title: name,
          subtitle: '${value ?? ''}'.isEmpty ? note : '$value',
          chevron: true,
          onTap: () => showActions(context, name, [
            (
              LucideIcons.folderOpen,
              'Choose a folder',
              () async {
                final l = await push<List<String>>(
                  context,
                  FolderScreen(
                    session: s,
                    path: '$value',
                    title: name,
                    choose: (folder: true, many: false, kinds: const []),
                  ),
                );
                if (l != null) await _set(r, l.first, again);
              },
            ),
            if ('${value ?? ''}'.isNotEmpty)
              (LucideIcons.x, 'No folder', () => _set(r, '', again)),
          ]),
        );
      case 'line':
        return Line(
          title: name,
          subtitle: '${value ?? ''}'.isEmpty ? note : '$value',
          chevron: true,
          onTap: () async {
            final v = await showSheet<String>(
              context,
              (_) => LineSheet(
                title: name,
                value: '${value ?? ''}',
                hint: '${r['hint'] ?? ''}',
              ),
            );
            if (v != null) await _set(r, v.trim(), again);
          },
        );
      default:
        return Line(
          title: name,
          subtitle: note,
          chevron: true,
          onTap: () async {
            if (r['key'] == 'importFont') {
              final l = await attempt(
                context,
                () => upload(s, kinds: const ['ttf', 'otf', 'woff', 'woff2']),
              );
              if (l == null || l.isEmpty || !mounted) return;
              await attempt(
                context,
                () => s.far.ask('import', ['font', l.first]),
              );
              return again();
            }
            // The speech models: chosen and fetched in the desktop's own window.
            await attempt(context, () => s.far.ask('run', ['settings']));
            if (mounted) {
              await push(context, LiveScreen(session: s, title: name));
            }
          },
        );
    }
  }

  List<Widget> _picture(
    Json r,
    String kind,
    String opacity,
    Future<void> Function() again,
  ) => [
    Line(
      icon: LucideIcons.image,
      title: r['picture'] == true ? 'Another picture' : 'Choose a picture',
      onTap: () async {
        final l = await attempt(
          context,
          () => upload(s, kinds: const ['png', 'jpg', 'jpeg', 'webp', 'gif']),
        );
        if (l == null || l.isEmpty || !mounted) return;
        await attempt(context, () => s.far.ask('import', [kind, l.first]));
        await again();
      },
    ),
    if (r['picture'] == true) ...[
      Line(
        icon: LucideIcons.trash2,
        title: 'Remove the picture',
        danger: true,
        onTap: () async {
          await attempt(context, () => s.far.ask('import', [kind, '']));
          await again();
        },
      ),
      _Slide(
        name: 'Colour over it',
        note: '',
        value: ((r['opacity'] ?? 0.85) as num).toDouble(),
        min: 0,
        max: 1,
        step: 0.05,
        onDone: (v) async {
          await attempt(context, () => s.far.ask('set', [opacity, v]));
          await again();
        },
      ),
    ],
  ];

  Widget _value(String v) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 150),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            v,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, color: context.tones.muted),
          ),
        ),
        const SizedBox(width: 5),
        Icon(LucideIcons.chevronsUpDown, size: 14, color: context.tones.dim),
      ],
    ),
  );

  Future<(Object?,)?> _pick(String name, List<Json> l, Object? at) =>
      showSheet<(Object?,)>(
        context,
        (c) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
          children: [
            SheetHead(name),
            Tiles(
              children: [
                for (final o in l)
                  ChoiceTile(
                    title: '${o['name']}',
                    on: '${o['id']}' == '$at',
                    onTap: () => Navigator.pop(c, (o['id'],)),
                  ),
              ],
            ),
          ],
        ),
      );
}

/// A line of text that may be left empty.
class LineSheet extends StatefulWidget {
  const LineSheet({
    super.key,
    required this.title,
    required this.value,
    this.hint = '',
    this.note = '',
    this.secret = false,
  });
  final String title, value, hint, note;
  final bool secret;
  @override
  State<LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends State<LineSheet> {
  late final _text = TextEditingController(text: widget.value);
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
        Text(
          widget.title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        if (widget.note.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(widget.note, style: TextStyle(color: context.tones.muted)),
        ],
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          autofocus: true,
          autocorrect: false,
          obscureText: widget.secret,
          decoration: InputDecoration(hintText: widget.hint),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.pop(context, _text.text),
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

class _Slide extends StatefulWidget {
  const _Slide({
    required this.name,
    required this.note,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onDone,
  });
  final String name, note;
  final double value, min, max, step;
  final ValueChanged<double> onDone;
  @override
  State<_Slide> createState() => _SlideState();
}

class _SlideState extends State<_Slide> {
  double? _now;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, v = _now ?? widget.value;
    final whole = widget.step >= 1;
    double near(double v) => double.parse(
      ((v / widget.step).round() * widget.step).toStringAsFixed(4),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.name,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                widget.max <= 1
                    ? '${(v * 100).round()}%'
                    : whole
                    ? '${v.round()}'
                    : v.toStringAsFixed(2),
                style: TextStyle(fontSize: 14, color: t.muted),
              ),
            ],
          ),
          if (widget.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                widget.note,
                style: TextStyle(fontSize: 13, color: t.dim),
              ),
            ),
          Slider(
            value: v.clamp(widget.min, widget.max),
            min: widget.min,
            max: widget.max,
            padding: const EdgeInsets.symmetric(vertical: 10),
            onChanged: (v) => setState(() => _now = near(v)),
            onChangeEnd: (v) {
              widget.onDone(near(v));
              _now = null;
            },
          ),
        ],
      ),
    );
  }
}

/// The desktop's themes; one of the phone's files becomes a new one.
class ThemesScreen extends StatelessWidget {
  const ThemesScreen({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) => Loader(
    load: () async => rows(await session.far.ask('themes')),
    builder: (context, l, again) => DeskPage(
      title: 'Desktop themes',
      onRefresh: again,
      actions: [
        IconBtn(
          LucideIcons.filePlus,
          label: 'Import a theme',
          color: context.tones.text,
          onTap: () async {
            final f = await attempt(
              context,
              () => upload(session, kinds: const ['json']),
            );
            if (f == null || f.isEmpty || !context.mounted) return;
            await attempt(
              context,
              () => session.far.ask('import', ['theme', f.first]),
            );
            await again();
          },
        ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(
            builder: (context, box) {
              final n = box.maxWidth > 560 ? 3 : 2;
              final w = (box.maxWidth - 12 * (n - 1)) / n;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final v in l)
                    SizedBox(
                      width: w,
                      child: _Theme(
                        v,
                        onTap: () async {
                          await attempt(
                            context,
                            () => session.far.ask('set', ['theme', v['id']]),
                          );
                          await again();
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _Theme extends StatelessWidget {
  const _Theme(this.v, {required this.onTap});
  final Json v;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, on = v['on'] == true;
    final bg = paint(v['bg']) ?? t.back, fg = paint(v['fg']) ?? t.text;
    final p = [for (final c in words(v['palette'])) paint(c) ?? fg];
    Widget bar(double w, Color c) => Container(
      width: w,
      height: 7,
      margin: const EdgeInsets.only(right: 6),
      decoration: ShapeDecoration(color: c, shape: squircle(3.5)),
    );
    return Semantics(
      selected: on,
      child: Tap(
        label: '${v['name']}',
        scale: 0.97,
        onTap: onTap,
        child: Container(
          decoration: ShapeDecoration(
            color: bg,
            shape: squircle(
              22,
              side: BorderSide(
                color: on ? t.accent : t.border,
                width: on ? 2.4 : 1,
              ),
            ),
          ),
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (p.length > 6) ...[
                Row(children: [bar(16, p[2]), bar(38, fg), bar(22, p[4])]),
                const SizedBox(height: 7),
                Row(children: [bar(28, p[5]), bar(20, p[3])]),
                const SizedBox(height: 7),
                Row(
                  children: [bar(12, p[1]), bar(44, fg.withValues(alpha: 0.6))],
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${v['name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                  if (on)
                    Icon(
                      LucideIcons.check,
                      size: 16,
                      color: paint(v['accent']) ?? fg,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the desktop does by a key: here by a tap. And which key that is.
/// Does one of the desktop's commands there, and shows here what comes of it.
Future<void> runCommand(BuildContext context, Session s, Json c) async {
  final v = await attempt(
    context,
    () async => await s.far.ask('run', [c['id']]) as Json,
  );
  if (v == null || !context.mounted) return;
  say(context, '${c['name']}: done on the desktop');
  await follow(context, s, v, title: '${c['name']}');
}

class CommandsScreen extends StatefulWidget {
  const CommandsScreen({super.key, required this.session});
  final Session session;
  @override
  State<CommandsScreen> createState() => _CommandsScreenState();
}

class _CommandsScreenState extends State<CommandsScreen> {
  final _find = TextEditingController();
  Session get s => widget.session;
  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Loader(
    load: () async => rows(await s.far.ask('commands')),
    builder: (context, l, again) {
      final t = context.tones, q = _find.text.toLowerCase();
      return DeskPage(
        title: 'Commands and shortcuts',
        onRefresh: again,
        children: [
          SearchField(
            controller: _find,
            hint: 'Find a command',
            onChanged: (_) => setState(() {}),
          ),
          Group(
            children: [
              for (final c in l)
                if ('${c['name']} ${c['keys']}'.toLowerCase().contains(q))
                  Line(
                    title: '${c['name']}',
                    trailing: Tap(
                      label: 'Change the keys of ${c['name']}',
                      onTap: () async {
                        final v = await showSheet<(Json?,)>(
                          context,
                          (_) => _Bind(c),
                        );
                        if (v == null || !context.mounted) return;
                        await attempt(
                          context,
                          () => s.far.ask('bind', [c['id'], v.$1]),
                        );
                        await again();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          '${c['keys']}'.isEmpty ? 'set' : '${c['keys']}',
                          style: mono.copyWith(
                            fontSize: 13,
                            color: '${c['keys']}'.isEmpty
                                ? t.dim
                                : c['own'] == true
                                ? t.accent
                                : t.muted,
                          ),
                        ),
                      ),
                    ),
                    onTap: () => runCommand(context, s, c),
                  ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
            child: Text(
              'A tap does it on the desktop now. Tap the keys to change them.',
              style: TextStyle(fontSize: 13, color: t.dim),
            ),
          ),
        ],
      );
    },
  );
}

class _Bind extends StatefulWidget {
  const _Bind(this.c);
  final Json c;
  @override
  State<_Bind> createState() => _BindState();
}

class _BindState extends State<_Bind> {
  late final Json _b = {...(widget.c['bound'] as Json? ?? const {})};
  late final _key = TextEditingController(text: '${_b['key'] ?? ''}');

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          '${widget.c['name']}',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (k, n) in const [
            ('ctrl', 'Ctrl'),
            ('shift', 'Shift'),
            ('alt', 'Alt'),
            ('meta', 'Cmd / Win'),
          ])
            Pill(
              label: n,
              on: _b[k] == true,
              onTap: () => setState(() => _b[k] = _b[k] != true),
            ),
        ],
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _key,
        autocorrect: false,
        inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
        decoration: const InputDecoration(hintText: 'Key: T, F5, ArrowUp…'),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: () => Navigator.pop(context, (
          <String, dynamic>{
            ..._b,
            'key': _key.text.length == 1
                ? _key.text.toUpperCase()
                : _key.text.isEmpty
                ? null
                : _key.text,
          },
        )),
        child: const Text('Save'),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: () => Navigator.pop(context, (null,)),
        child: Text(
          '${widget.c['standard']}'.isEmpty
              ? 'No keys, as at first'
              : 'Back to ${widget.c['standard']}',
        ),
      ),
    ],
  );
}

class CliScreen extends StatelessWidget {
  const CliScreen({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) => Loader(
    load: () async => '${await session.far.ask('cli')}',
    builder: (context, text, _) => DeskPage(
      title: 'Command line',
      subtitle: 'terminalvibe on ${session.name}',
      actions: [
        IconBtn(
          LucideIcons.copy,
          label: 'Copy',
          color: context.tones.text,
          onTap: () => copy(context, text),
        ),
      ],
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: SelectableText(
            text,
            style: mono.copyWith(color: context.tones.text, height: 1.5),
          ),
        ),
      ],
    ),
  );
}

/// How other phones reach this desktop.
class PhoneScreen extends StatelessWidget {
  const PhoneScreen({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) => Loader(
    load: () async => await session.far.run('mobile:pairing') as Json,
    builder: (context, v, again) {
      final l = v['addresses'] is List ? v['addresses'] as List : const [];
      String at(Object? a) => a is Json ? '${a['address'] ?? a['host']}' : '$a';
      return DeskPage(
        title: 'Phone app',
        subtitle: 'How phones reach ${session.name}',
        onRefresh: again,
        children: [
          Group(
            children: [
              Line(
                icon: v['listening'] == true
                    ? LucideIcons.wifi
                    : LucideIcons.wifiOff,
                title: v['listening'] == true
                    ? 'Phones can connect'
                    : 'Not reachable for phones',
                subtitle: 'Port ${v['port']}',
                trailing: const SizedBox(),
              ),
              for (final a in l)
                Line(
                  icon: LucideIcons.network,
                  title: at(a),
                  trailing: const SizedBox(),
                  onTap: () => copy(context, at(a)),
                ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(22, 14, 22, 0),
            child: Text(
              'To pair another phone, open Settings, Advanced, Phone app on the desktop and scan the code there.',
              style: TextStyle(fontSize: 13.5, height: 1.45),
            ),
          ),
        ],
      );
    },
  );
}
