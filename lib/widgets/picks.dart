import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../session.dart';
import '../theme.dart';
import 'common.dart';
import 'models.dart';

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
      (_) => ModelSheet(session: s, thread: thread),
    );

Future<void> showAccess(BuildContext context, Session s, String thread) =>
    showSheet<void>(context, (_) => _Access(session: s, thread: thread));

class _Access extends StatefulWidget {
  const _Access({required this.session, required this.thread});
  final Session session;
  final String thread;
  @override
  State<_Access> createState() => _AccessState();
}

class _AccessState extends State<_Access> {
  late final _store = widget.session.open(widget.thread);
  late final _agents = widget.session.desktop.agents(thread: widget.thread);

  @override
  void dispose() {
    widget.session.leave(widget.thread);
    super.dispose();
  }

  void _set(String access) {
    HapticFeedback.selectionClick();
    final to = Navigator.of(context).context;
    Navigator.pop(context);
    attempt(to, () async {
      await widget.session.desktop.setPicks(
        thread: widget.thread,
        access: access,
      );
      widget.session.desktop.refresh();
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _agents,
    builder: (context, got) => ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final t = context.tones, now = _store.head?.picks;
        if (got.hasError) {
          return SizedBox(
            height: 240,
            child: Blank(icon: LucideIcons.wifiOff, title: told(got.error!)),
          );
        }
        final agent = got.data?.where((a) => a.id == now?.harness).firstOrNull;
        if (now == null || agent == null) {
          return const SizedBox(
            height: 200,
            child: Center(child: Pulse(size: 24)),
          );
        }
        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
          children: [
            const SheetHead('What it may do'),
            Tiles(
              children: [
                for (final a in agent.access)
                  () {
                    final (icon, color) = accessLook(t, a.id);
                    return ChoiceTile(
                      leading: Icon(icon, size: 20, color: color),
                      title: a.name,
                      subtitle: _means(a.id),
                      on: a.id == now.access,
                      onTap: () => _set(a.id),
                    );
                  }(),
              ],
            ),
          ],
        );
      },
    ),
  );

  static String _means(String id) => switch (id) {
    'default' => 'Asks before it changes files or runs commands',
    'auto' => 'Decides by itself what is safe, and asks for the rest',
    'acceptEdits' || 'accept-edits' => 'Edits files, and asks before commands',
    'read-only' => 'Reads, but changes nothing without asking',
    'workspace-write' => 'Changes files in its folder',
    'build' => 'Works, and asks when it matters',
    'plan' => 'Reads and plans, but changes nothing',
    'bypassPermissions' ||
    'full' ||
    'yolo' => 'Never asks. It can do all that you can',
    _ => '',
  };
}
