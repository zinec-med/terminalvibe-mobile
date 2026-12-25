import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../desk/kit.dart';
import '../desk/live.dart';
import '../src/rust/api/types.dart';
import '../voice.dart';
import '../widgets/ask.dart';
import '../widgets/composer.dart';
import '../widgets/entry.dart';
import '../widgets/steps.dart';
import 'files.dart';
import 'preview.dart';
import 'review.dart';
import 'terminals.dart';
import 'threads.dart';

/// A chat. Without [id], one that is still to begin.
class ThreadScreen extends StatefulWidget {
  const ThreadScreen({super.key, this.id, this.folder, this.beside = false});
  final String? id, folder;

  /// Next to the list, on a wide screen.
  final bool beside;
  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  late final AppState _app;
  late final Session _s;
  final _composer = GlobalKey<ComposerState>();
  final _scroll = ScrollController();

  String? _id;
  ThreadStore? _store;
  Future<String?>? _making;
  String? _folder;

  /// Made here, and nothing was sent yet: it goes away with the screen.
  bool _unused = false;

  /// What is shown while the user reads further up: nothing moves under their eyes.
  List<Entry>? _still;
  bool _down = true;

  /// Sent, and not yet seen in the chat.
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _app = Scope.of(context);
    _s = _app.session!;
    _folder = widget.folder ?? _app.store.folder;
    _scroll.addListener(_scrolled);
    if (widget.id != null) {
      _attach(widget.id!);
    } else if (!widget.beside) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensure());
    }
  }

  void _attach(String id) {
    _id = id;
    _app.threadsShown.add(id);
    _store = _s.open(id)..addListener(_news);
    _news();
  }

  void _detach() {
    final id = _id;
    if (id == null) return;
    _store?.removeListener(_news);
    _app.threadsShown.remove(id);
    _s.leave(id);
    _id = null;
    _store = null;
  }

  @override
  void dispose() {
    final id = _id;
    final draft = _composer.currentState?.empty == false;
    _detach();
    if (_unused && id != null && !draft) {
      _s.drafts.remove(id);
      _s.desktop.delete(thread: id).catchError((Object _) {});
    }
    _scroll.dispose();
    if (Mouth.reading.value != null) Mouth.stop();
    super.dispose();
  }

  /// The thread's id; makes it when there is none yet.
  Future<String?> _ensure() async {
    if (_id != null) return _id;
    return _making ??= () async {
      final folder = (_folder ?? '').isEmpty ? null : _folder;
      try {
        final id = await _s.desktop.createThread(folder: folder);
        if (!mounted) {
          await _s.desktop.delete(thread: id);
          return null;
        }
        setState(() {
          _unused = true;
          _attach(id);
        });
        return id;
      } catch (e) {
        if (mounted) say(context, told(e));
        return null;
      } finally {
        _making = null;
      }
    }();
  }

  Future<void> _chooseFolder() async {
    final f = await chooseFolder(context, _s);
    if (f != null && mounted) await _workIn(f.$1);
  }

  Future<void> _workIn(String folder) async {
    await _making;
    if (!mounted) return;
    final old = _unused ? _id : null;
    setState(() {
      _detach();
      _folder = folder;
      _unused = false;
    });
    _app.store.setFolder(folder);
    if (old != null) {
      unawaited(_s.desktop.delete(thread: old).catchError((Object _) {}));
    }
    await _ensure();
  }

  int _count = -1;
  void _news() {
    if (!mounted) return;
    final store = _store!;
    if (store.entries.length != _count) {
      _count = store.entries.length;
      _gone = false;
    }
    if (store.entries.isNotEmpty) _unused = false;
    if (_down) _still = null;
    setState(() {});
    // A stopped agent may have used up its plan: the desktop knows until when.
    final h = store.head, now = h != null && !h.working && !h.starting;
    if (now && !_rests) {
      _askQuota();
      _askUndo();
    }
    if (!now) _quota = _undo = null;
    _rests = now;
  }

  bool _rests = false;

  /// When the plan is back, and whether the thread goes on by itself then.
  ({int at, bool set})? _quota;
  Future<void> _askQuota([bool? on]) async {
    final far = _s.reach, id = _id;
    if (far == null || id == null || !far.knows('quota')) return;
    Future<void> get() async {
      final v = await far.ask('quota', [id, on]);
      if (!mounted || _id != id) return;
      setState(
        () => _quota = v is Json && v['at'] is int && v['at'] > v['now']
            ? (at: v['at'] as int, set: v['set'] == true)
            : null,
      );
    }

    if (on != null) return attempt(context, get);
    try {
      await get();
    } catch (_) {
      // The thread itself says what stopped it.
    }
  }

  /// What the last turn did to the files, when it can be taken back.
  Json? _undo;
  Future<void> _askUndo() async {
    final far = _s.reach, id = _id;
    if (far == null || id == null || !far.knows('undo')) return;
    _undo = null;
    try {
      final v = await far.ask('undo', [id]);
      if (v is! Json) return;
      final asked = _store?.entries
          .where((e) => e.kind == EntryKind.user)
          .lastOrNull;
      // Another turn's, from before it kept them.
      if ((v['at'] as int) < (asked?.at ?? 0) - 60000) return;
      final to = v['to'] ?? await far.run('git:snapshot', [v['cwd']]);
      if (to == null || to == v['from']) return;
      var files = [
        for (final f in rows(
          await far.run('git:turn-diff', [v['cwd'], v['from'], to]),
        ))
          '${f['path']}',
      ];
      // Others worked in that folder at the time: only what this one touched is its own.
      if (v['mixed'] == true) {
        final own = {
          for (final e in _store?.entries ?? const <Entry>[])
            if (e.kind == EntryKind.changes && e.at >= (asked?.at ?? 0))
              for (final f in e.files) f.path,
        };
        files = files.where(own.contains).toList();
      }
      if (!mounted || _id != id || !_rests || files.isEmpty) return;
      setState(() => _undo = {...v, 'to': to, 'files': files});
    } catch (_) {
      // Without it nothing is offered.
    }
  }

  Future<void> _takeBack() async {
    final u = _undo, id = _id;
    if (u == null || id == null) return;
    final files = words(u['files']);
    final what = files.length == 1 ? 'one file' : '${files.length} files';
    final ok = await confirm(
      context,
      title: 'Undo what this turn changed?',
      text:
          'On the desktop, $what will be as before it: '
          '${files.take(3).map(folderName).join(', ')}'
          '${files.length > 3 ? ' and ${files.length - 3} more' : ''}.',
      action: 'Undo',
    );
    if (!ok || !mounted) return;
    await attempt(context, () async {
      final r = await _s.far.run('git:undo-turn', [
        u['cwd'],
        u['from'],
        u['to'],
        files,
      ]);
      if (r is! Json || r['ok'] != true) {
        throw r is Json ? '${r['error']}' : 'It could not be undone.';
      }
      await _s.far.ask('undo', [id, u['to']]);
      if (!mounted) return;
      setState(() => _undo = null);
      say(context, 'Undid the changes to $what');
    });
  }

  void _scrolled() {
    final down = _scroll.offset < 60;
    if (down == _down) return;
    setState(() {
      _down = down;
      _still = down ? null : _store?.entries;
    });
  }

  void _toEnd() {
    setState(() => _still = null);
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  void _sent(String id) {
    if (!mounted) return;
    setState(() {
      _unused = false;
      _gone = true;
    });
    if (_scroll.hasClients) _toEnd();
  }

  void _say(String text) => attempt(context, () async {
    await _s.desktop.send(
      thread: _id!,
      text: text,
      photos: const [],
      mode: _store?.head?.working ?? false ? SendMode.queue : SendMode.send,
      sendAt: 0,
    );
    _s.desktop.refresh();
    _sent(_id!);
  });

  void _remark(String text) => _composer.currentState?.insert(text);
  void _mention(String path) => _composer.currentState?.insert('@$path');

  void _file(String path) =>
      openFile(context, _s, _id!, path, onMention: _mention);

  void _review(List<FileChange> files, String title, [String? at]) =>
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ReviewScreen(
            title: title,
            files: files,
            at: at,
            onRemark: _remark,
            base: _s.row(_id ?? '')?.cwd ?? '',
          ),
        ),
      );

  /// All the thread changed, each file once.
  List<FileChange> get _changes {
    final by = <String, FileChange>{};
    for (final e in _store?.entries ?? const <Entry>[]) {
      if (e.kind != EntryKind.changes) continue;
      for (final f in e.files) {
        final had = by[f.path];
        by[f.path] = had == null
            ? f
            : FileChange(
                path: f.path,
                added: had.added + f.added,
                removed: had.removed + f.removed,
                patch: [
                  had.patch,
                  f.patch,
                ].where((p) => p.isNotEmpty).join('\n'),
              );
      }
    }
    return by.values.toList();
  }

  // ── Looks ──

  @override
  Widget build(BuildContext context) {
    final t = context.tones, store = _store, h = store?.head;
    final changes = _changes;
    final entries = _still ?? store?.entries ?? const <Entry>[];
    final fresh =
        widget.id == null || (store != null && h != null && !store.gone);
    final blank =
        entries.isEmpty &&
        !_gone &&
        !(h?.working ?? false) &&
        (widget.id == null || h != null);
    final title = h == null || h.title.isEmpty
        ? (_id == null ? 'New thread' : _s.row(_id!)?.title ?? 'Thread')
        : h.title;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: TopBar(
        back: !widget.beside,
        middle: blank ? const SizedBox() : _title(t, h, title),
        actions: [
          if (changes.isNotEmpty)
            Tap(
              label: 'Review the changes',
              onTap: () => _review(changes, 'Changes'),
              child: Container(
                height: 44,
                padding: const EdgeInsets.only(left: 14, right: 4),
                alignment: Alignment.center,
                child: Counts(
                  added: changes.fold(0, (n, f) => n + f.added),
                  removed: changes.fold(0, (n, f) => n + f.removed),
                ),
              ),
            ),
          if (h != null)
            IconBtn(
              LucideIcons.ellipsis,
              label: 'More',
              color: t.text,
              onTap: () => _more(h, title, changes),
            ),
        ],
      ),
      body: store?.gone ?? false
          ? const Blank(title: 'This thread was deleted on the desktop')
          : Column(
              children: [
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: () => FocusScope.of(context).unfocus(),
                          child: blank
                              ? _hero(t, h)
                              : _id != null && h == null
                              ? _s.status.state == LinkState.offline
                                    ? Blank(
                                        title: 'Can’t reach ${_s.name}',
                                        text: 'This thread hasn’t been opened on this phone before. It appears as soon as the desktop answers.',
                                        action: Pill(
                                          label: 'Try again',
                                          onTap: _s.desktop.refresh,
                                        ),
                                      )
                                    : const Center(child: Pulse(size: 26))
                              : Builder(
                                  // Its context knows the bar that lies on top.
                                  builder: (context) => _chat(
                                    t,
                                    h,
                                    entries,
                                    MediaQuery.paddingOf(context).top,
                                  ),
                                ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 28,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: [t.back, t.back.withValues(alpha: 0)],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 10,
                        left: 0,
                        right: 0,
                        child: Center(child: _toEndButton(t)),
                      ),
                    ],
                  ),
                ),
                if (fresh) _foot(t, h, changes.isNotEmpty, blank),
              ],
            ),
    );
  }

  Widget _title(Tones t, ThreadHead? h, String title) {
    final where = [
      if (h != null && h.cwd.isNotEmpty) projectName(h.cwd),
      if (h != null && h.branch.isNotEmpty) h.branch,
    ].join('  ·  ');
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600),
        ),
        if (!_s.online)
          Text(
            _store?.old ?? false ? 'Offline: from the last visit' : 'Offline',
            style: TextStyle(fontSize: 12.5, color: t.warn),
          )
        else if (where.isNotEmpty)
          Text(
            where,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: t.dim),
          ),
      ],
    );
  }

  /// Nothing was said yet: what the desktop shows then, too.
  Widget _hero(Tones t, ThreadHead? h) {
    final folder = h?.cwd ?? _folder ?? '';
    final none = widget.id == null
        ? (_folder ?? '').isEmpty
        : projectName(folder) == noProject;
    final near = [
      if (widget.id == null)
        for (final p in projectsOf(_s.threads?.rows ?? const []))
          if (p.$1 != noProject && p.$2.isNotEmpty && p.$2 != folder) p,
    ].take(4).toList();
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        reverse: true,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: box.maxHeight,
            minWidth: double.infinity,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(height: MediaQuery.paddingOf(context).top),
              Image.asset(
                'assets/brand/mark.png',
                width: 42,
                color: t.accent,
                filterQuality: FilterQuality.medium,
              ),
              const SizedBox(height: 20),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  'What should we work on?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 25,
                    height: 1.2,
                    letterSpacing: -0.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Pill(
                    icon: none ? LucideIcons.folder : null,
                    leading: none
                        ? null
                        : ProjectIcon(
                            key: ValueKey(folder),
                            session: _s,
                            path: folder,
                            size: 17,
                          ),
                    label: none ? noProject : projectName(folder),
                    trailing: widget.id == null
                        ? LucideIcons.chevronDown
                        : null,
                    onTap: widget.id == null ? _chooseFolder : null,
                  ),
                  if (h != null && h.branch.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Pill(icon: LucideIcons.gitBranch, label: h.branch),
                    ),
                  ],
                ],
              ),
              if (near.isNotEmpty) ...[
                const SizedBox(height: 30),
                Text(
                  'Recent projects',
                  style: TextStyle(fontSize: 13, color: t.dim),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (name, cwd) in near)
                        Pill(
                          leading: ProjectIcon(
                            key: ValueKey(cwd),
                            session: _s,
                            path: cwd,
                            size: 17,
                          ),
                          label: name,
                          onTap: () => _workIn(cwd),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chat(Tones t, ThreadHead? h, List<Entry> entries, double top) {
    final working = (h?.working ?? false) || (h?.starting ?? false) || _gone;
    final last = entries.lastOrNull;
    // Steps tell themselves that they run.
    final tail =
        working &&
        _still == null &&
        h?.ask == null &&
        !(last?.kind == EntryKind.steps && last!.steps.lastOrNull != null);
    final n = entries.length;
    final list = ListView.builder(
      controller: _scroll,
      reverse: true,
      // A short chat begins at the top.
      shrinkWrap: n < 12,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(18, top + 18, 18, 16),
      itemCount: n + 1,
      findChildIndexCallback: (key) {
        if (key is! ValueKey<String>) return null;
        final i = entries.indexWhere((e) => e.key == key.value);
        return i < 0 ? null : n - i;
      },
      itemBuilder: (context, i) {
        if (i == 0) {
          return AnimatedSize(
            duration: const Duration(milliseconds: 180),
            child: !tail
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Row(
                      children: [
                        const SizedBox(width: 18, child: Pulse()),
                        const SizedBox(width: 10),
                        Shimmer(
                          child: Text(
                            h == null || h.label.isEmpty ? 'Working' : h.label,
                            style: TextStyle(fontSize: 14.5, color: t.muted),
                          ),
                        ),
                        if (h != null && h.since > 0) ...[
                          const SizedBox(width: 9),
                          Elapsed(
                            since: h.since,
                            style: TextStyle(fontSize: 13.5, color: t.dim),
                          ),
                        ],
                      ],
                    ),
                  ),
          );
        }
        final at = n - i, e = entries[at];
        final next = at + 1 < n ? entries[at + 1] : null;
        return EntryView(
          key: ValueKey(e.key),
          session: _s,
          thread: _id!,
          entry: e,
          before: at > 0 ? entries[at - 1] : null,
          running: working && next == null,
          // The end of a turn: here is what can be done with the reply.
          closes:
              e.kind == EntryKind.reply &&
              !(working && next == null) &&
              (next == null ||
                  next.kind == EntryKind.user ||
                  next.kind == EntryKind.changes),
          live: next == null,
          onFile: _file,
          onAgent: _agent,
          onReview: _review,
          onUndo: next == null && _undo != null ? _takeBack : null,
          onSay: _say,
          onFork: _fork,
          onReuse: _remark,
        );
      },
    );
    return Align(alignment: Alignment.topCenter, child: list);
  }

  Widget _toEndButton(Tones t) {
    final news =
        _still != null &&
        !identical(_still, _store?.entries) &&
        _still!.lastOrNull != _store?.entries.lastOrNull;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 160),
      child: _down
          ? const SizedBox()
          : Tap(
              label: 'To the end',
              onTap: _toEnd,
              child: Container(
                height: 40,
                padding: EdgeInsets.symmetric(horizontal: news ? 15 : 11),
                decoration: raised(t, 15, color: news ? t.accent : null),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.arrowDown,
                      size: 17,
                      color: news ? t.onAccent : t.text,
                    ),
                    if (news) ...[
                      const SizedBox(width: 7),
                      Text(
                        'New',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: t.onAccent,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  Widget _foot(Tones t, ThreadHead? h, bool changed, bool blank) => SafeArea(
    top: false,
    child: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (h != null) _trays(t, h, changed),
              if (h?.ask case final a?)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.5,
                  ),
                  child: SingleChildScrollView(
                    child: AskCard(
                      margin: const EdgeInsets.only(bottom: 8),
                      session: _s,
                      thread: h!.id,
                      ask: a,
                    ),
                  ),
                ),
              Composer(
                key: _composer,
                open: blank,
                session: _s,
                id: _id,
                head: h,
                ensure: _ensure,
                onSent: _sent,
                onSide: _id == null ? null : _app.openThread,
                onFocus: widget.beside && _id == null ? _ensure : null,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /// What waits, runs beside, or belongs to the thread; and what may come next.
  Widget _trays(Tones t, ThreadHead h, bool changed) {
    final d = _s.desktop;
    final urls = [for (final p in h.procs) ...p.urls];
    final idle = !h.working && !h.starting && h.ask == null && h.queued.isEmpty;
    final pills = <Widget>[
      if (_quota case final q? when idle)
        Pill(
          icon: q.set ? LucideIcons.alarmClockCheck : LucideIcons.alarmClock,
          label: q.set
              ? 'Goes on at ${clock(context, q.at)}'
              : 'Resume at ${clock(context, q.at)}',
          color: t.warn,
          on: q.set,
          onTap: () => _askQuota(!q.set),
        ),
      if (h.interrupted && idle)
        Pill(
          icon: LucideIcons.play,
          label: 'Continue',
          color: t.accent,
          onTap: () => attempt(context, () async {
            await d.resume(thread: h.id);
            d.refresh();
          }),
        ),
      if (h.queued.isNotEmpty)
        Pill(
          icon: h.queuePaused ? LucideIcons.pause : LucideIcons.listOrdered,
          label: h.queuePaused
              ? '${h.queued.length} on hold'
              : '${h.queued.length} waiting',
          color: t.text,
          onTap: () => _queue(h.id),
        ),
      if (h.tasks.isNotEmpty)
        Pill(
          leading: const Pulse(size: 12),
          label: h.tasks.length == 1
              ? h.tasks.first.description
              : '${h.tasks.length} tasks',
          color: t.text,
          onTap: () => _tasks(h),
        ),
      if (h.procs.isNotEmpty)
        Pill(
          icon: urls.isEmpty ? LucideIcons.activity : LucideIcons.globe,
          label: urls.isEmpty
              ? (h.procs.length == 1
                    ? h.procs.first.command.split(' ').first
                    : '${h.procs.length} programs')
              : Uri.tryParse(urls.first)?.authority ?? urls.first,
          color: t.text,
          onTap: () => _procs(h),
        ),
      if (h.sides.isNotEmpty)
        Pill(
          icon: LucideIcons.messageSquareDashed,
          label: h.sides.length == 1
              ? h.sides.first.title
              : '${h.sides.length} side chats',
          onTap: () => h.sides.length == 1
              ? _app.openThread(h.sides.first.id)
              : showActions(context, 'Side chats', [
                  for (final s in h.sides)
                    (
                      LucideIcons.messageSquareDashed,
                      s.title,
                      () => _app.openThread(s.id),
                    ),
                ]),
        ),
      if (h.parent case final p?) ...[
        Pill(
          icon: LucideIcons.cornerLeftUp,
          label: p.title,
          onTap: () => _app.openThread(p.id),
        ),
        if (p.side && idle && (_store?.entries.isNotEmpty ?? false))
          Pill(
            icon: LucideIcons.cornerUpLeft,
            label: 'Bring the answer back',
            onTap: _bringBack,
          ),
      ],
      if (idle && !h.interrupted && changed)
        for (final (icon, label, text) in _next)
          Pill(icon: icon, label: label, onTap: () => _say(text)),
    ];
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      alignment: Alignment.bottomCenter,
      child: pills.isEmpty
          ? const SizedBox(width: double.infinity)
          : SizedBox(
              height: 46,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                itemCount: pills.length,
                separatorBuilder: (_, _) => const SizedBox(width: 7),
                itemBuilder: (_, i) => ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 230),
                  child: pills[i],
                ),
              ),
            ),
    );
  }

  /// What usually follows a change. The agent does it: it knows what it did.
  static const _next = [
    (
      LucideIcons.gitCommitHorizontal,
      'Commit',
      'Commit the changes of this thread, with a fitting message.',
    ),
    (
      LucideIcons.arrowUpFromLine,
      'Commit and push',
      'Commit the changes of this thread with a fitting message, and push the branch.',
    ),
    (
      LucideIcons.gitPullRequest,
      'Pull request',
      'Commit what is open, push the branch and open a pull request with a clear title and description. Give me its link.',
    ),
    (
      LucideIcons.flaskConical,
      'Run the tests',
      'Run the project’s tests and tell me the result. If one fails because of these changes, fix it.',
    ),
  ];
  static const _more2 = [
    (
      LucideIcons.scanSearch,
      'Look for mistakes',
      'Review the changes of this thread critically: bugs, missing tests, leftovers. Don’t change anything yet, tell me what you found.',
    ),
    (
      LucideIcons.gitMerge,
      'Bring the branch up to date',
      'Bring this branch up to date with the default branch, and resolve conflicts.',
    ),
  ];

  // ── What can be done ──

  Future<void> _more(ThreadHead h, String title, List<FileChange> changes) {
    final d = _s.desktop;
    Future<void> run(Future<void> Function() f) => attempt(context, () async {
      await f();
      d.refresh();
    });
    return showActions(
      context,
      title,
      [
        if (changes.isNotEmpty)
          (
            LucideIcons.fileDiff,
            'Review the changes',
            () => _review(changes, 'Changes'),
          ),
        (
          LucideIcons.gitBranch,
          'Git and checks…',
          () => showActions(context, 'Ask the agent to…', [
            for (final (icon, label, text) in [..._next, ..._more2])
              (icon, label, () => _say(text)),
          ]),
        ),
        (
          LucideIcons.fileSearch,
          'Find a file',
          () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => FindFileScreen(
                session: _s,
                thread: h.id,
                onMention: (p) {
                  Navigator.pop(context);
                  _mention(p);
                },
              ),
            ),
          ),
        ),
        (
          LucideIcons.squareTerminal,
          'Terminal in this folder',
          () => terminalAt(context, _s, h.cwd),
        ),
        (LucideIcons.globe, 'Preview an app', () => askPreview(context, _s)),
        if (_undo != null)
          (LucideIcons.undo2, 'Undo the last turn’s changes', _takeBack),
        if (_s.reach != null)
          (
            LucideIcons.monitor,
            'Open in the desktop’s window',
            () => attempt(context, () async {
              await _s.far.ask('go', ['', h.id]);
              if (mounted) await push(context, LiveScreen(session: _s));
            }),
          ),
        (
          LucideIcons.messageSquareDashed,
          'Ask beside, in a side chat',
          () => _side(h.id),
        ),
        (
          h.pinned ? LucideIcons.pinOff : LucideIcons.pin,
          h.pinned ? 'Unpin' : 'Pin',
          () => run(() => d.pin(thread: h.id, on_: !h.pinned)),
        ),
        if (!h.working)
          (
            h.settled ? LucideIcons.archiveRestore : LucideIcons.archive,
            h.settled ? 'Reopen' : 'Settle',
            () => run(() async {
              await d.settle(thread: h.id, on_: !h.settled);
              if (!h.settled && mounted && !widget.beside) {
                Navigator.pop(context);
              }
            }),
          ),
        (
          LucideIcons.pencilLine,
          'Rename',
          () => renameThread(context, _s, h.id, title),
        ),
        (
          LucideIcons.wandSparkles,
          'Find a new title',
          () => run(() => d.retitle(thread: h.id)),
        ),
        (
          LucideIcons.power,
          'End the agent’s program',
          () => run(() => d.stopAgent(thread: h.id)),
        ),
        (
          LucideIcons.trash2,
          'Delete',
          () async {
            if (!await deleteThread(context, _s, h.id, title)) return;
            if (!mounted) return;
            widget.beside ? _app.beside.value = null : Navigator.pop(context);
          },
        ),
      ],
      danger: {'Delete'},
    );
  }

  Future<void> _side(String id) async {
    final text = await askText(
      context,
      title: 'Ask beside',
      hint: 'It knows this thread, and doesn’t disturb it',
      action: 'Ask',
      lines: 3,
    );
    if (text == null || !mounted) return;
    final side = await attempt(
      context,
      () => _s.desktop.sideChat(thread: id, text: text),
    );
    if (side != null) _app.openThread(side);
  }

  Future<void> _bringBack() async {
    final p = _store?.head?.parent;
    await attempt(context, () async {
      await _s.desktop.bringBack(thread: _id!);
      if (p != null) _app.openThread(p.id);
    });
  }

  Future<void> _fork(ForkPoint at) async {
    final ok = await confirm(
      context,
      title: 'Go on from here in a new thread?',
      text: 'It knows all up to this reply. This thread stays as it is.',
      action: 'Fork',
    );
    if (!ok || !mounted) return;
    final id = await attempt(
      context,
      () => _s.desktop.fork(thread: _id!, at: at),
    );
    if (id != null) _app.openThread(id);
  }

  Future<void> _agent(SubRef sub) async {
    final id = await attempt(
      context,
      () => _s.desktop.openSubagent(thread: _id!, sub: sub),
    );
    if (id != null) _app.openThread(id);
  }

  Future<void> _queue(String id) => showSheet<void>(
    context,
    (context) => Watched(
      session: _s,
      id: id,
      builder: (context, store) {
        final h = store.head, t = context.tones, d = _s.desktop;
        if (h == null || h.queued.isEmpty) {
          return const Padding(
            padding: EdgeInsets.fromLTRB(20, 10, 20, 34),
            child: Text('Nothing waits any more'),
          );
        }
        Future<void> run(Future<void> Function() f) =>
            attempt(context, () async {
              await f();
              d.refresh();
            });
        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 14),
          children: [
            SheetTitle(
              'Waiting messages',
              trailing: TextButton(
                onPressed: () => run(() => d.queuePause(thread: id)),
                child: Text(h.queuePaused ? 'Go on' : 'Hold'),
              ),
            ),
            for (final q in h.queued)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            q.text,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, height: 1.4),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            q.sendAt > 0
                                ? 'At ${clock(context, q.sendAt)}'
                                : 'When the agent is done',
                            style: TextStyle(fontSize: 13, color: t.dim),
                          ),
                        ],
                      ),
                    ),
                    IconBtn(
                      LucideIcons.arrowUp,
                      label: 'Send now',
                      box: 40,
                      size: 18,
                      onTap: () =>
                          run(() => d.queueSend(thread: id, message: q.id)),
                    ),
                    IconBtn(
                      LucideIcons.pencilLine,
                      label: 'Edit',
                      box: 40,
                      size: 17,
                      onTap: () => run(() async {
                        final text = await d.queueEdit(
                          thread: id,
                          message: q.id,
                        );
                        if (!context.mounted) return;
                        Navigator.pop(context);
                        if (text != null) _remark(text);
                      }),
                    ),
                    IconBtn(
                      LucideIcons.x,
                      label: 'Remove',
                      box: 40,
                      size: 18,
                      onTap: () =>
                          run(() => d.queueRemove(thread: id, message: q.id)),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );

  Future<void> _tasks(ThreadHead h) => showSheet<void>(
    context,
    (c) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 14),
      children: [
        const SheetTitle('Running beside'),
        for (final k in h.tasks)
          Line(
            inset: 20,
            leading: const Pulse(),
            title: k.description,
            onTap: k.sub == null
                ? null
                : () {
                    Navigator.pop(c);
                    _agent(k.sub!);
                  },
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (k.startedAt > 0)
                  Elapsed(
                    since: k.startedAt,
                    style: TextStyle(fontSize: 13, color: c.tones.dim),
                  ),
                IconBtn(
                  LucideIcons.circleStop,
                  label: 'Stop',
                  box: 40,
                  onTap: () {
                    Navigator.pop(c);
                    attempt(
                      context,
                      () => _s.desktop.stopTask(thread: h.id, task: k.id),
                    );
                  },
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Future<void> _procs(ThreadHead h) => showSheet<void>(
    context,
    (c) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 14),
      children: [
        const SheetTitle('Programs of this thread'),
        for (final p in h.procs) ...[
          Line(
            inset: 20,
            icon: LucideIcons.activity,
            title: p.command,
            trailing: IconBtn(
              LucideIcons.circleStop,
              label: 'Stop',
              box: 40,
              onTap: () {
                Navigator.pop(c);
                attempt(
                  context,
                  () => _s.desktop.stopProc(thread: h.id, pid: p.pid),
                );
              },
            ),
          ),
          for (final u in p.urls)
            Line(
              inset: 20,
              icon: LucideIcons.globe,
              title: u,
              chevron: true,
              onTap: () {
                Navigator.pop(c);
                openPreview(context, _s, u);
              },
            ),
        ],
      ],
    ),
  );
}
