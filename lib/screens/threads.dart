import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../session.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';
import '../widgets/ask.dart';
import '../widgets/common.dart';
import '../widgets/steps.dart';
import 'pair.dart';

class ThreadsPage extends StatefulWidget {
  const ThreadsPage({super.key, required this.session});
  final Session session;
  @override
  State<ThreadsPage> createState() => _ThreadsPageState();
}

class _ThreadsPageState extends State<ThreadsPage> {
  bool _settled = false;
  String? _folder;

  /// Several at once. Null: not choosing.
  Set<String>? _chosen;

  @override
  Widget build(BuildContext context) {
    final app = Scope.of(context), s = widget.session;
    final pad = MediaQuery.paddingOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([s, app.beside]),
      builder: (context, _) {
        final all = s.threads, t = context.tones;
        final items = <Widget>[
          SizedBox(height: pad.top),
          LinkBar(
            session: s,
            onPair: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const PairScreen()),
            ),
          ),
        ];
        if (all == null || all.rows.isEmpty) {
          return Column(
            children: [
              ...items,
              Expanded(
                child: all != null
                    ? Blank(
                        icon: LucideIcons.messagesSquare,
                        title: 'What should we work on?',
                        text: 'Start a thread here, and it opens on the desktop as well.',
                        action: FilledButton.icon(
                          icon: const Icon(LucideIcons.squarePen, size: 18),
                          label: const Text('New thread'),
                          onPressed: app.openNew,
                        ),
                      )
                    : s.online || s.status.state == LinkState.connecting
                    ? const Center(child: Pulse(size: 26))
                    : const Blank(
                        icon: LucideIcons.wifiOff,
                        title: 'Nothing to show yet',
                        text: 'Threads appear once the desktop was reached. After that they can be read without it, too.',
                      ),
              ),
              const SizedBox(height: 90),
            ],
          );
        }
        final folders = <String>{
          for (final r in all.rows)
            if (r.folder.isNotEmpty) r.folder,
        };
        if (!folders.contains(_folder)) _folder = null;
        final rows = all.rows.where(
          (r) => _folder == null || r.folder == _folder,
        );
        final asks = rows.where((r) => r.asks).toList();
        final working = rows.where((r) => r.working && !r.asks).toList();
        final rest = rows.where((r) => !r.asks && !r.working).toList();
        final pinned = rest.where((r) => r.pinned).toList();
        final settled = rest.where((r) => r.settled && !r.pinned).toList();
        final open = rest.where((r) => !r.settled && !r.pinned).toList();
        items.addAll([
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _chosen == null ? 'Threads' : '${_chosen!.length} chosen',
                    style: const TextStyle(
                      fontSize: 30,
                      letterSpacing: -0.6,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (_chosen case final l?) ...[
                  IconBtn(
                    LucideIcons.archive,
                    label: 'Settle',
                    onTap: l.isEmpty ? null : () => _each(l, _settle),
                  ),
                  IconBtn(
                    LucideIcons.trash2,
                    label: 'Delete',
                    color: t.bad,
                    onTap: l.isEmpty ? null : () => _delete(l),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _chosen = null),
                    child: const Text('Done'),
                  ),
                ],
              ],
            ),
          ),
          if (folders.length > 1) _folders(folders),
          if (asks.isNotEmpty) ...[
            SectionTitle('Needs you', color: t.warn),
            for (final r in asks) _Asking(key: Key(r.id), session: s, row: r),
          ],
          if (working.isNotEmpty) ...[
            const SectionTitle('Working'),
            for (final (i, r) in working.indexed)
              i < 4 ? _Working(key: Key(r.id), session: s, row: r) : _tile(r),
          ],
          ..._part('Pinned', pinned),
          ..._part(
            asks.isEmpty && working.isEmpty && pinned.isEmpty ? '' : 'Recent',
            open,
          ),
          if (settled.isNotEmpty) ...[
            Tap(
              scale: 1,
              onTap: () => setState(() => _settled = !_settled),
              child: SectionTitle(
                'Settled  ${settled.length}',
                trailing: AnimatedRotation(
                  turns: _settled ? 0.5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(LucideIcons.chevronDown, size: 17, color: t.dim),
                ),
              ),
            ),
            if (_settled) ...settled.map(_tile),
          ],
          SizedBox(height: 110 + pad.bottom),
        ]);
        return RefreshIndicator(
          edgeOffset: pad.top,
          backgroundColor: t.surface,
          onRefresh: () async {
            s.desktop.refresh();
            await Future<void>.delayed(const Duration(milliseconds: 600));
          },
          child: ListView.builder(
            padding: EdgeInsets.zero,
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: items.length,
            itemBuilder: (_, i) => items[i],
          ),
        );
      },
    );
  }

  Widget _folders(Set<String> l) => SizedBox(
    height: 44,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      children: [
        for (final f in <String?>[null, ...l])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Pill(
              label: f ?? 'All',
              on: _folder == f,
              onTap: () => setState(() => _folder = f),
            ),
          ),
      ],
    ),
  );

  List<Widget> _part(String title, List<ThreadRow> l) => [
    if (l.isNotEmpty)
      title.isEmpty ? const SizedBox(height: 8) : SectionTitle(title),
    ...l.map(_tile),
  ];

  Future<void> _settle(String id) =>
      widget.session.desktop.settle(thread: id, on_: true);
  Future<void> _each(Set<String> l, Future<void> Function(String id) f) async {
    setState(() => _chosen = null);
    await attempt(context, () => l.map(f).wait);
  }

  Future<void> _delete(Set<String> l) async {
    final n = l.length == 1 ? 'this thread' : 'these ${l.length} threads';
    final ok = await confirm(
      context,
      title: 'Delete $n?',
      text: 'They are deleted on the desktop, too. This can’t be undone.',
      action: 'Delete',
      danger: true,
    );
    if (ok) await _each(l, (id) => widget.session.desktop.delete(thread: id));
  }

  Widget _tile(ThreadRow r) {
    final app = Scope.of(context), l = _chosen;
    final tile = ThreadTile(
      row: r,
      chosen: l?.contains(r.id),
      shown: app.wide && app.beside.value?.id == r.id,
      onTap: l == null
          ? () => app.openThread(r.id)
          : () =>
                setState(() => l.contains(r.id) ? l.remove(r.id) : l.add(r.id)),
      onLongPress: l != null
          ? null
          : () => threadActions(
              context,
              widget.session,
              r,
              onChoose: () => setState(() => _chosen = {r.id}),
            ),
    );
    final t = context.tones;
    if (l != null || r.working || r.asks) return tile;
    return Dismissible(
      key: ValueKey(r.id),
      background: _under(
        t,
        r.pinned ? LucideIcons.pinOff : LucideIcons.pin,
        r.pinned ? 'Unpin' : 'Pin',
        Alignment.centerLeft,
      ),
      secondaryBackground: _under(
        t,
        r.settled ? LucideIcons.archiveRestore : LucideIcons.archive,
        r.settled ? 'Reopen' : 'Settle',
        Alignment.centerRight,
      ),
      // The row goes where it belongs when the desktop has done it.
      confirmDismiss: (way) async {
        HapticFeedback.lightImpact();
        final d = widget.session.desktop;
        await attempt(
          context,
          () => way == DismissDirection.startToEnd
              ? d.pin(thread: r.id, on_: !r.pinned)
              : d.settle(thread: r.id, on_: !r.settled),
        );
        return false;
      },
      child: tile,
    );
  }

  Widget _under(Tones t, IconData icon, String label, Alignment at) =>
      Container(
        alignment: at,
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: ShapeDecoration(color: t.active, shape: squircle(18)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: t.accent),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(color: t.accent, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
}

/// Keeps a thread open for as long as the widget is there.
class Watched extends StatefulWidget {
  const Watched({
    super.key,
    required this.session,
    required this.id,
    required this.builder,
  });
  final Session session;
  final String id;
  final Widget Function(BuildContext context, ThreadStore store) builder;
  @override
  State<Watched> createState() => _WatchedState();
}

class _WatchedState extends State<Watched> {
  late final _store = widget.session.open(widget.id);
  @override
  void dispose() {
    widget.session.leave(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) => widget.builder(context, _store),
  );
}

/// A question that can be answered without opening its thread.
class _Asking extends StatelessWidget {
  const _Asking({super.key, required this.session, required this.row});
  final Session session;
  final ThreadRow row;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, app = Scope.of(context);
    void open() => app.openThread(row.id);
    final header = Tap(
      scale: 0.99,
      onTap: open,
      child: Row(
        children: [
          AgentIcon(row.icon, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              row.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          Text(row.folder, style: TextStyle(fontSize: 13, color: t.dim)),
          Icon(LucideIcons.chevronRight, size: 17, color: t.dim),
        ],
      ),
    );
    return Watched(
      session: session,
      id: row.id,
      builder: (context, store) {
        final ask = store.head?.ask;
        return ask == null
            ? Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                padding: const EdgeInsets.all(16),
                decoration: ShapeDecoration(
                  color: t.surface,
                  shape: squircle(
                    24,
                    side: BorderSide(color: t.warn.withValues(alpha: 0.4)),
                  ),
                ),
                child: header,
              )
            : AskCard(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                session: session,
                thread: row.id,
                ask: ask,
                header: header,
              );
      },
    );
  }
}

/// What an agent does right now.
class _Working extends StatelessWidget {
  const _Working({super.key, required this.session, required this.row});
  final Session session;
  final ThreadRow row;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, app = Scope.of(context);
    return Tap(
      scale: 0.985,
      onTap: () => app.openThread(row.id),
      onLongPress: () => threadActions(context, session, row),
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        padding: const EdgeInsets.fromLTRB(16, 13, 14, 14),
        decoration: raised(t, 24, lift: 0.4),
        child: Column(
          children: [
            Row(
              children: [
                AgentIcon(row.icon, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    row.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (row.since > 0) ...[
                  const SizedBox(width: 10),
                  Elapsed(
                    since: row.since,
                    style: TextStyle(fontSize: 13, color: t.dim),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 9),
            Watched(
              session: session,
              id: row.id,
              builder: (context, store) => Row(
                children: [
                  const SizedBox(width: 3),
                  const Pulse(),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Shimmer(
                      child: Text(
                        nowDoing(store),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: t.muted),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ThreadTile extends StatelessWidget {
  const ThreadTile({
    super.key,
    required this.row,
    required this.onTap,
    this.onLongPress,
    this.chosen,
    this.shown = false,
  });
  final ThreadRow row;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Null: not choosing several.
  final bool? chosen;
  final bool shown;

  @override
  Widget build(BuildContext context) {
    final r = row, t = context.tones;
    final where = [
      if (r.folder.isNotEmpty) r.folder,
      if (r.branch.isNotEmpty) r.branch,
      if (r.folder.isEmpty && r.model.isNotEmpty) r.model,
    ].join('  ·  ');
    return Tap(
      scale: 0.985,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8),
        padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
        decoration: ShapeDecoration(
          color: chosen == true || shown
              ? t.active
              : t.active.withValues(alpha: 0),
          shape: squircle(18),
        ),
        child: Row(
          children: [
            if (chosen == null)
              _Sign(row: r)
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: Icon(
                  chosen! ? LucideIcons.circleCheck : LucideIcons.circle,
                  size: 22,
                  color: chosen! ? t.accent : t.dim,
                ),
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: r.done ? FontWeight.w600 : FontWeight.w500,
                      color: r.settled ? t.muted : t.text,
                    ),
                  ),
                  if (where.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      where,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: t.dim),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (r.draft) ...[
              Icon(
                LucideIcons.pencilLine,
                size: 14,
                color: t.dim,
                semanticLabel: 'Has a draft',
              ),
              const SizedBox(width: 8),
            ],
            if (r.working && r.since > 0)
              Elapsed(
                since: r.since,
                style: TextStyle(fontSize: 13, color: t.accent),
              )
            else
              Text(
                ago(r.updated),
                style: TextStyle(fontSize: 13, color: t.dim),
              ),
          ],
        ),
      ),
    );
  }
}

/// The agent, with how its thread stands at the corner, as in the desktop's tabs.
class _Sign extends StatelessWidget {
  const _Sign({required this.row});
  final ThreadRow row;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    final (icon, color) = row.asks
        ? (LucideIcons.circleQuestionMark, t.warn)
        : row.done
        ? (LucideIcons.circleCheck, t.good)
        : row.pinned
        ? (LucideIcons.pin, t.dim)
        : (null, t.dim);
    return SizedBox.square(
      dimension: 40,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: t.surface,
              shape: squircle(14, side: BorderSide(color: t.line, width: 0.8)),
            ),
            child: AgentIcon(row.icon, size: 21),
          ),
          if (row.working || icon != null)
            Positioned(
              right: -4,
              bottom: -4,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: t.back,
                  shape: BoxShape.circle,
                ),
                child: row.working
                    ? const Pulse(size: 11)
                    : Icon(icon, size: 13, color: color),
              ),
            ),
        ],
      ),
    );
  }
}

/// What can be done to a thread without opening it.
Future<void> threadActions(
  BuildContext context,
  Session s,
  ThreadRow r, {
  VoidCallback? onChoose,
}) {
  final d = s.desktop;
  Future<void> run(Future<void> Function() f) => attempt(context, f);
  return showActions(
    context,
    r.title,
    [
      if (r.working)
        (LucideIcons.circleStop, 'Stop', () => run(() => d.stop(thread: r.id))),
      (
        r.pinned ? LucideIcons.pinOff : LucideIcons.pin,
        r.pinned ? 'Unpin' : 'Pin',
        () => run(() => d.pin(thread: r.id, on_: !r.pinned)),
      ),
      if (!r.working)
        (
          r.settled ? LucideIcons.archiveRestore : LucideIcons.archive,
          r.settled ? 'Reopen' : 'Settle',
          () => run(() => d.settle(thread: r.id, on_: !r.settled)),
        ),
      (
        LucideIcons.pencilLine,
        'Rename',
        () => renameThread(context, s, r.id, r.title),
      ),
      if (onChoose != null)
        (LucideIcons.listChecks, 'Choose several', onChoose),
      (
        LucideIcons.trash2,
        'Delete',
        () => deleteThread(context, s, r.id, r.title),
      ),
    ],
    danger: {'Delete'},
  );
}

Future<void> renameThread(
  BuildContext context,
  Session s,
  String id,
  String title,
) async {
  final t = await askText(context, title: 'Rename thread', value: title);
  if (t != null && context.mounted) {
    await attempt(context, () => s.desktop.rename(thread: id, title: t));
  }
}

/// True: it is gone.
Future<bool> deleteThread(
  BuildContext context,
  Session s,
  String id,
  String title,
) async {
  final ok = await confirm(
    context,
    title: 'Delete this thread?',
    text: '“$title” is deleted on the desktop, too. This can’t be undone.',
    action: 'Delete',
    danger: true,
  );
  if (!ok || !context.mounted) return false;
  return await attempt(context, () async {
        await s.desktop.delete(thread: id);
        return true;
      }) ??
      false;
}

/// Where a new thread works. `('',)`: in no project.
Future<(String,)?> chooseFolder(BuildContext context, Session s) =>
    showSheet<(String,)>(context, (_) => _Projects(session: s));

class _Projects extends StatefulWidget {
  const _Projects({required this.session});
  final Session session;
  @override
  State<_Projects> createState() => _ProjectsState();
}

class _ProjectsState extends State<_Projects> {
  late final _projects = widget.session.desktop.projects();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _projects,
    builder: (context, l) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 10),
      children: [
        const SheetTitle('Work in'),
        if (l.connectionState != ConnectionState.done)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: Pulse(size: 22)),
          ),
        if (l.hasError)
          Line(inset: 20, icon: LucideIcons.wifiOff, title: told(l.error!)),
        for (final p in l.data ?? const <Project>[])
          Line(
            inset: 20,
            leading: ProjectIcon(session: widget.session, path: p.path),
            title: p.name,
            subtitle: shortPath(p.path),
            onTap: () => Navigator.pop(context, (p.path,)),
          ),
        Line(
          inset: 20,
          icon: LucideIcons.folderSearch,
          title: 'Another folder…',
          onTap: () async {
            final p = await askText(
              context,
              title: 'Folder on the desktop',
              hint: '~/projects/app',
              action: 'Use it',
            );
            if (p != null && context.mounted) Navigator.pop(context, (p,));
          },
        ),
        Line(
          inset: 20,
          icon: LucideIcons.messageSquare,
          title: 'No project',
          subtitle: 'It gets an empty folder of its own',
          onTap: () => Navigator.pop(context, ('',)),
        ),
      ],
    ),
  );
}

class ProjectIcon extends StatefulWidget {
  const ProjectIcon({
    super.key,
    required this.session,
    required this.path,
    this.size = 20,
  });
  final Session session;
  final String path;
  final double size;
  @override
  State<ProjectIcon> createState() => _ProjectIconState();
}

class _ProjectIconState extends State<ProjectIcon> {
  late final Future<Uint8List?> _icon = widget.session.desktop
      .projectIcon(folder: widget.path)
      .catchError((Object _) => null);
  @override
  Widget build(BuildContext context) {
    final folder = Icon(
      LucideIcons.folder,
      size: widget.size,
      color: context.tones.muted,
    );
    return SizedBox.square(
      dimension: widget.size,
      child: FutureBuilder(
        future: _icon,
        builder: (_, i) => i.data == null
            ? folder
            : ClipRSuperellipse(
                borderRadius: BorderRadius.circular(5),
                child: Image.memory(i.data!, errorBuilder: (_, _, _) => folder),
              ),
      ),
    );
  }
}
