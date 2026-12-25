import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Step;

import '../session.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';
import 'code.dart';
import 'common.dart';

IconData stepIcon(StepKind k) => switch (k) {
  StepKind.thinking => LucideIcons.brain,
  StepKind.command => LucideIcons.squareTerminal,
  StepKind.read => LucideIcons.fileText,
  StepKind.edit => LucideIcons.filePen,
  StepKind.search => LucideIcons.search,
  StepKind.web => LucideIcons.globe,
  StepKind.look => LucideIcons.image,
  StepKind.agent => LucideIcons.bot,
  StepKind.tool => LucideIcons.wrench,
};

/// One step while it happens: `Reading main.rs`.
String doing(Step s) {
  final what = s.summary.split('\n').first;
  return switch (s.kind) {
    StepKind.thinking => 'Thinking',
    StepKind.command => what.isEmpty ? 'Running a command' : 'Running $what',
    StepKind.read => 'Reading ${folderName(what)}',
    StepKind.edit => 'Editing ${folderName(what)}',
    StepKind.search => 'Searching $what',
    StepKind.web => 'Looking at $what',
    StepKind.look => 'Looking at ${folderName(what)}',
    StepKind.agent => what.isEmpty ? 'Waiting for a subagent' : what,
    StepKind.tool => what.isEmpty ? s.name : '${s.name} $what',
  }.trim();
}

/// What the agent of a thread does at this moment, in a line.
String nowDoing(ThreadStore t) {
  final h = t.head;
  if (h != null && h.starting) return 'Starting';
  final last = t.entries.lastOrNull;
  if (last != null) {
    if (last.kind == EntryKind.steps && last.steps.isNotEmpty) {
      return doing(last.steps.last);
    }
    if (last.kind == EntryKind.reply) {
      final text = [
        for (final b in last.blocks)
          if (b.kind == BlockKind.text) b.text,
      ].join(' ').replaceAll(RegExp(r'[*`#>\s]+'), ' ').trim();
      if (text.isNotEmpty) {
        // Its end is the news.
        return text.length > 90 ? '…${text.substring(text.length - 88)}' : text;
      }
    }
  }
  return h == null || h.label.isEmpty ? 'Working' : h.label;
}

/// What a row of steps did, in a line: `Edited 2 files, ran 3 commands`.
String did(List<Step> l) {
  int n(StepKind k) => l.where((s) => s.kind == k).length;
  String some(int n, String one, String many) => n == 1 ? one : '$n $many';
  final edits = {
    for (final s in l)
      if (s.kind == StepKind.edit)
        ...s.files.isEmpty ? [s.summary] : s.files.map((f) => f.path),
  }.length;
  final parts = [
    if (edits > 0) 'edited ${some(edits, 'a file', 'files')}',
    if (n(StepKind.command) case final c when c > 0)
      'ran ${some(c, 'a command', 'commands')}',
    if (n(StepKind.read) case final c when c > 0)
      'read ${some(c, 'a file', 'files')}',
    if (n(StepKind.search) case final c when c > 0) 'searched the code',
    if (n(StepKind.web) case final c when c > 0) 'used the web',
    if (n(StepKind.look) case final c when c > 0) 'looked at a picture',
    if (n(StepKind.agent) case final c when c > 0)
      'started ${some(c, 'a subagent', 'subagents')}',
    if (n(StepKind.tool) case final c when c > 0)
      'used ${some(c, l.firstWhere((s) => s.kind == StepKind.tool).name, 'tools')}',
  ];
  final s = parts.isEmpty ? 'thought about it' : parts.join(', ');
  return s[0].toUpperCase() + s.substring(1);
}

/// The steps between two replies: one line, all of them when it is pressed.
class StepsView extends StatefulWidget {
  const StepsView({
    super.key,
    required this.steps,
    required this.running,
    required this.onAgent,
    required this.onChanges,
  });
  final List<Step> steps;
  final bool running;
  final void Function(SubRef sub) onAgent;
  final void Function(List<FileChange> files, String title) onChanges;
  @override
  State<StepsView> createState() => _StepsViewState();
}

class _StepsViewState extends State<StepsView> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, l = widget.steps;
    final failed = l.any((s) => s.failed);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tap(
          scale: 0.99,
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _open = !_open);
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: widget.running
                      ? const Pulse()
                      : Icon(
                          failed
                              ? LucideIcons.circleAlert
                              : stepIcon(
                                  l
                                      .lastWhere(
                                        (s) => s.kind != StepKind.thinking,
                                        orElse: () => l.last,
                                      )
                                      .kind,
                                ),
                          size: 16,
                          color: t.dim,
                        ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Shimmer(
                    on: widget.running,
                    child: Text(
                      widget.running ? doing(l.last) : did(l),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14.5, color: t.muted),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: _open ? 0.25 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: Icon(LucideIcons.chevronRight, size: 15, color: t.dim),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Container(
                  margin: const EdgeInsets.only(left: 8, top: 2, bottom: 4),
                  padding: const EdgeInsets.only(left: 12),
                  decoration: BoxDecoration(
                    border: Border(left: BorderSide(color: t.line, width: 1.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final s in l) _line(t, s)],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _line(Tones t, Step s) {
    final added = s.files.fold(0, (n, f) => n + f.added);
    final removed = s.files.fold(0, (n, f) => n + f.removed);
    final code = s.kind == StepKind.command || s.kind == StepKind.search;
    return Tap(
      scale: 0.99,
      onTap: () => s.sub != null
          ? widget.onAgent(s.sub!)
          : s.files.any((f) => f.patch.isNotEmpty)
          ? widget.onChanges(s.files, s.name)
          : showStep(context, s),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Row(
          children: [
            if (s.running)
              const SizedBox(width: 15, child: Pulse(size: 12))
            else
              Icon(
                s.failed ? LucideIcons.circleAlert : stepIcon(s.kind),
                size: 15,
                color: s.failed ? t.bad : t.dim,
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                s.kind == StepKind.thinking
                    ? s.summary
                    : s.summary.isEmpty
                    ? s.name
                    : s.kind == StepKind.read || s.kind == StepKind.edit
                    ? folderName(s.summary.split('\n').first)
                    : s.summary.split('\n').first,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: code
                    ? mono.copyWith(fontSize: 12.5, color: t.muted)
                    : TextStyle(
                        fontSize: 14,
                        color: t.muted,
                        fontStyle: s.kind == StepKind.thinking
                            ? FontStyle.italic
                            : null,
                      ),
              ),
            ),
            if (added + removed > 0) ...[
              const SizedBox(width: 8),
              Counts(added: added, removed: removed),
            ],
            if (s.sub != null)
              Icon(LucideIcons.chevronRight, size: 14, color: t.dim),
          ],
        ),
      ),
    );
  }
}

class Counts extends StatelessWidget {
  const Counts({super.key, required this.added, required this.removed});
  final int added, removed;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, s = mono.copyWith(fontSize: 12.5);
    return Text.rich(
      TextSpan(
        children: [
          if (added > 0)
            TextSpan(
              text: '+$added',
              style: s.copyWith(color: t.good),
            ),
          if (added > 0 && removed > 0) TextSpan(text: ' ', style: s),
          if (removed > 0)
            TextSpan(
              text: '−$removed',
              style: s.copyWith(color: t.bad),
            ),
        ],
      ),
    );
  }
}

/// All of one step: what was asked, and what came of it.
Future<void> showStep(
  BuildContext context,
  Step s,
) => showSheet<void>(context, tall: true, (context) {
  final t = context.tones;
  final asked = s.detail.isEmpty ? s.summary : s.detail;
  Widget part(String title, String text, String lang) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 10, 0, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: t.dim,
                ),
              ),
            ),
            IconBtn(
              LucideIcons.copy,
              label: 'Copy',
              box: 32,
              size: 15,
              onTap: () => copy(context, text),
            ),
          ],
        ),
      ),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: ShapeDecoration(color: t.back, shape: squircle(16)),
        child: SelectableText.rich(
          colored(
            t,
            text.length > 60000 ? '${text.substring(0, 60000)}…' : text,
            lang,
            mono.copyWith(color: t.text),
          ),
        ),
      ),
    ],
  );
  return ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
    children: [
      Row(
        children: [
          Icon(stepIcon(s.kind), size: 18, color: s.failed ? t.bad : t.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              s.name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
          if (s.failed)
            Text('Failed', style: TextStyle(fontSize: 13.5, color: t.bad))
          else if (s.running)
            const Pulse(),
        ],
      ),
      if (s.kind == StepKind.thinking)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SelectableText(
            asked,
            style: TextStyle(fontSize: 15, height: 1.55, color: t.muted),
          ),
        )
      else ...[
        if (asked.isNotEmpty)
          part(
            s.kind == StepKind.command ? 'Command' : 'Asked',
            asked,
            s.kind == StepKind.command ? 'bash' : '',
          ),
        if (s.output.isNotEmpty)
          part(
            'Output',
            s.output,
            s.kind == StepKind.read ? languageOf(s.summary) : '',
          ),
      ],
    ],
  );
});

/// What a turn changed.
class ChangesView extends StatelessWidget {
  const ChangesView({
    super.key,
    required this.files,
    required this.onOpen,
    this.base = '',
    this.onUndo,
  });
  final String base;
  final VoidCallback? onUndo;
  final List<FileChange> files;
  final void Function(FileChange? file) onOpen;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    const most = 4;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        color: t.side,
        shape: squircle(20, side: BorderSide(color: t.line)),
      ),
      child: Column(
        children: [
          Tap(
            scale: 0.99,
            onTap: () => onOpen(null),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(
                children: [
                  Icon(LucideIcons.fileDiff, size: 17, color: t.muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      files.length == 1
                          ? 'One file changed'
                          : '${files.length} files changed',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Counts(
                    added: files.fold(0, (n, f) => n + f.added),
                    removed: files.fold(0, (n, f) => n + f.removed),
                  ),
                  const SizedBox(width: 6),
                  Icon(LucideIcons.chevronRight, size: 16, color: t.dim),
                ],
              ),
            ),
          ),
          Divider(color: t.line),
          const SizedBox(height: 4),
          for (final f in files.take(most))
            Tap(
              scale: 0.99,
              onTap: () => onOpen(f),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 7,
                ),
                child: Row(
                  children: [
                    Expanded(child: PathText(f.path, base: base)),
                    const SizedBox(width: 10),
                    Counts(added: f.added, removed: f.removed),
                  ],
                ),
              ),
            ),
          if (files.length > most)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'and ${files.length - most} more',
                  style: TextStyle(fontSize: 13, color: t.dim),
                ),
              ),
            ),
          if (onUndo != null)
            Align(
              alignment: Alignment.centerRight,
              child: Tap(
                onTap: onUndo,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.undo2, size: 15, color: t.muted),
                      const SizedBox(width: 7),
                      Text(
                        'Undo',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: t.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

/// The file's name, then quietly where it is.
/// A path as it is told from inside [folder].
String within(String path, String folder) =>
    folder.isNotEmpty && path.startsWith('$folder/')
    ? path.substring(folder.length + 1)
    : path;

class PathText extends StatelessWidget {
  const PathText(this.path, {super.key, this.size = 13.5, this.base = ''});
  final String path;

  /// The thread's folder: what is in it is told from there.
  final String base;
  final double size;
  @override
  Widget build(BuildContext context) {
    final name = folderName(path), t = context.tones;
    final at = path.lastIndexOf(name);
    var dir = at > 0 ? path.substring(0, at - 1) : '';
    dir = dir == base ? '' : within(dir, base);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: name,
            style: TextStyle(color: t.text, fontWeight: FontWeight.w500),
          ),
          if (dir.isNotEmpty)
            TextSpan(
              text: '  $dir',
              style: TextStyle(color: t.dim),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: size),
    );
  }
}
