import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../session.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'terminal.dart';

class TerminalsPage extends StatefulWidget {
  const TerminalsPage({super.key, required this.session, required this.shown});
  final Session session;
  final bool shown;
  @override
  State<TerminalsPage> createState() => _TerminalsPageState();
}

class _TerminalsPageState extends State<TerminalsPage> {
  List<TerminalRow>? _rows;
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    _watch();
  }

  @override
  void didUpdateWidget(TerminalsPage old) {
    super.didUpdateWidget(old);
    if (old.shown != widget.shown) _watch();
  }

  /// Only while they are looked at.
  void _watch() {
    if (widget.shown == (_sub != null)) return;
    if (!widget.shown) return _leave();
    _sub = widget.session.desktop.watchTerminals().listen((l) {
      if (mounted) setState(() => _rows = l);
    });
  }

  void _leave() {
    if (_sub == null) return;
    _sub?.cancel();
    _sub = null;
    widget.session.desktop.unwatchTerminals();
  }

  @override
  void dispose() {
    _leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = _rows, t = context.tones, pad = MediaQuery.paddingOf(context);
    return ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        final head = [
          SizedBox(height: pad.top),
          LinkBar(session: widget.session),
        ];
        if (l == null || l.isEmpty) {
          return Column(
            children: [
              ...head,
              Expanded(
                child: l != null
                    ? const Blank(
                        icon: LucideIcons.squareTerminal,
                        title: 'No terminal is open',
                        text: 'A new one opens on the desktop as well.',
                      )
                    : widget.session.online
                    ? const Center(child: Pulse(size: 26))
                    : const Blank(
                        icon: LucideIcons.wifiOff,
                        title: 'Terminals need the desktop',
                        text: 'They appear as soon as it is reached.',
                      ),
              ),
              const SizedBox(height: 90),
            ],
          );
        }
        final parts = <String, List<TerminalRow>>{};
        for (final r in l) {
          (parts[r.workspaceId] ??= []).add(r);
        }
        return RefreshIndicator(
          edgeOffset: pad.top,
          backgroundColor: t.surface,
          onRefresh: () async {
            widget.session.desktop.refresh();
            await Future<void>.delayed(const Duration(milliseconds: 600));
          },
          child: ListView(
            padding: EdgeInsets.only(bottom: 110 + pad.bottom),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              ...head,
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Text(
                  'Terminals',
                  style: TextStyle(
                    fontSize: 30,
                    letterSpacing: -0.6,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              for (final p in parts.values) ...[
                SectionTitle(p.first.workspace),
                Group(
                  children: [
                    for (final r in p)
                      Line(
                        icon: r.sshHost != null
                            ? LucideIcons.server
                            : LucideIcons.squareTerminal,
                        title: r.label,
                        subtitle: r.sshHost ?? _short(r.cwd),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (r.locked) ...[
                              Icon(
                                LucideIcons.lock,
                                size: 14,
                                color: t.dim,
                                semanticLabel: 'Locked',
                              ),
                              const SizedBox(width: 9),
                            ],
                            Text(
                              ago(r.updated),
                              style: TextStyle(color: t.dim, fontSize: 13),
                            ),
                          ],
                        ),
                        onTap: () => openTerminal(context, widget.session, r),
                        onLongPress: () =>
                            terminalActions(context, widget.session, r),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// The end of a long path says the most.
String _short(String path) {
  final p = path.split('/').where((s) => s.isNotEmpty).toList();
  return p.length <= 3 ? path : '…/${p.sublist(p.length - 2).join('/')}';
}

Future<void> openTerminal(BuildContext context, Session s, TerminalRow t) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TerminalScreen(session: s, row: t),
      ),
    );

/// A new one, in a folder.
Future<void> terminalAt(BuildContext context, Session s, String folder) async {
  final id = await attempt(
    context,
    () => s.desktop.createTerminal(folder: folder.isEmpty ? null : folder),
  );
  if (id == null || !context.mounted) return;
  await openTerminal(context, s, _made(id, cwd: folder));
}

TerminalRow _made(String id, {Workspace? space, SshHost? host, String? cwd}) =>
    TerminalRow(
      id: id,
      workspaceId: space?.id ?? '',
      workspace: space?.label ?? '',
      label: host?.name ?? 'Terminal',
      cwd: cwd ?? '',
      shell: '',
      sshHost: host?.name,
      locked: false,
      updated: 0,
    );

Future<void> terminalActions(
  BuildContext context,
  Session s,
  TerminalRow t, {
  VoidCallback? onClosed,
  ValueChanged<String>? onRenamed,
}) => showActions(
  context,
  t.label,
  [
    (
      LucideIcons.pencilLine,
      'Rename',
      () async {
        final n = await askText(
          context,
          title: 'Rename terminal',
          value: t.label,
        );
        if (n == null || !context.mounted) return;
        await attempt(context, () async {
          await s.desktop.renameTerminal(id: t.id, name: n);
          s.desktop.refresh();
          onRenamed?.call(n);
        });
      },
    ),
    (
      t.locked ? LucideIcons.lockOpen : LucideIcons.lock,
      t.locked ? 'Unlock' : 'Lock against closing',
      () => attempt(context, () async {
        await s.desktop.lockTerminal(id: t.id, on_: !t.locked);
        s.desktop.refresh();
      }),
    ),
    (
      LucideIcons.x,
      'Close',
      () async {
        final ok = await confirm(
          context,
          title: 'Close this terminal?',
          text: 'What runs in “${t.label}” ends, on the desktop too.',
          action: 'Close',
          danger: true,
        );
        if (!ok || !context.mounted) return;
        final gone = await attempt(
          context,
          () => s.desktop.closeTerminal(id: t.id),
        );
        s.desktop.refresh();
        if (gone == true) {
          onClosed?.call();
        } else if (gone == false && context.mounted) {
          say(context, 'The desktop keeps this one open');
        }
      },
    ),
  ],
  danger: {'Close'},
);

/// A shell here, or one of the desktop's SSH hosts; in the workspace that is chosen.
Future<void> newTerminal(BuildContext context, Session s) async {
  final made = await showSheet<TerminalRow>(
    context,
    (_) => _NewTerminal(session: s),
  );
  if (made != null && context.mounted) await openTerminal(context, s, made);
}

class _NewTerminal extends StatefulWidget {
  const _NewTerminal({required this.session});
  final Session session;
  @override
  State<_NewTerminal> createState() => _NewTerminalState();
}

class _NewTerminalState extends State<_NewTerminal> {
  List<Workspace> _spaces = const [];
  List<SshHost> _hosts = const [];
  Workspace? _in;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = widget.session.desktop;
    final r = await attempt(context, () => (d.workspaces(), d.sshHosts()).wait);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r case (final spaces, final hosts)?) {
        _spaces = spaces;
        _hosts = hosts;
      }
    });
  }

  Future<void> _make({SshHost? host}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final id = await attempt(
      context,
      () => widget.session.desktop.createTerminal(
        workspace: _in?.id,
        sshHost: host?.name,
      ),
    );
    if (!mounted) return;
    if (id == null) return setState(() => _busy = false);
    Navigator.pop(context, _made(id, space: _in, host: host));
  }

  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.only(bottom: 12),
    children: [
      SheetTitle('New terminal', trailing: _busy ? const Pulse() : null),
      SizedBox(
        height: 48,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
          children: [
            for (final w in _spaces)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Pill(
                  label: w.label,
                  on: _in?.id == w.id,
                  onTap: () => setState(() => _in = _in?.id == w.id ? null : w),
                ),
              ),
            Pill(
              icon: LucideIcons.plus,
              label: 'Workspace',
              onTap: () async {
                final n = await askText(
                  context,
                  title: 'New workspace',
                  hint: 'Name',
                  action: 'Create',
                );
                if (n == null || !context.mounted) return;
                final w = await attempt(
                  context,
                  () => widget.session.desktop.createWorkspace(name: n),
                );
                if (w != null && mounted) {
                  setState(() {
                    _spaces = [..._spaces, w];
                    _in = w;
                  });
                }
              },
            ),
          ],
        ),
      ),
      Line(
        inset: 20,
        icon: LucideIcons.squareTerminal,
        title: 'Shell on the desktop',
        chevron: true,
        onTap: _make,
      ),
      for (final h in _hosts)
        Line(
          inset: 20,
          icon: LucideIcons.server,
          title: h.name,
          subtitle: h.host.isEmpty
              ? null
              : h.user.isEmpty
              ? h.host
              : '${h.user}@${h.host}',
          chevron: true,
          onTap: () => _make(host: h),
        ),
    ],
  );
}
