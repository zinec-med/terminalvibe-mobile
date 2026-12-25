import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../screens/files.dart';
import '../session.dart';
import '../src/rust/api/desktop.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';
import '../voice.dart';
import 'code.dart';
import 'common.dart';
import 'live.dart';
import 'markdown.dart';
import 'steps.dart';

/// One part of a chat.
class EntryView extends StatelessWidget {
  const EntryView({
    super.key,
    required this.session,
    required this.thread,
    required this.entry,
    required this.before,
    required this.running,
    required this.closes,
    required this.live,
    required this.onFile,
    required this.onAgent,
    required this.onReview,
    this.onUndo,
    required this.onSay,
    required this.onFork,
    required this.onReuse,
  });
  final Session session;
  final String thread;
  final Entry entry;
  final Entry? before;

  /// The last one, while the agent works.
  final bool running;

  /// Ends a turn.
  final bool closes;

  /// Nothing was said after it: its buttons still count.
  final bool live;
  final void Function(String path) onFile;
  final void Function(SubRef sub) onAgent;
  final void Function(List<FileChange> files, String title, [String? at])
  onReview;

  /// Takes back what this turn changed. Null: it can't.
  final VoidCallback? onUndo;
  final void Function(String text) onSay;
  final void Function(ForkPoint at) onFork;
  final void Function(String text) onReuse;

  @override
  Widget build(BuildContext context) {
    final t = context.tones, e = entry;
    final quiet = {EntryKind.steps, EntryKind.reply, EntryKind.changes};
    final gap = before == null
        ? 0.0
        : quiet.contains(e.kind) && quiet.contains(before!.kind)
        ? 8.0
        : 22.0;
    return RepaintBoundary(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: Padding(
            padding: EdgeInsets.only(top: gap),
            child: switch (e.kind) {
              EntryKind.user => SizedBox(
                width: double.infinity,
                child: _User(
                  session: session,
                  thread: thread,
                  entry: e,
                  onReuse: onReuse,
                ),
              ),
              EntryKind.reply => _reply(context, t),
              EntryKind.steps => StepsView(
                steps: e.steps,
                running: running,
                onAgent: onAgent,
                onChanges: onReview,
              ),
              EntryKind.questions => _answers(t),
              EntryKind.changes => ChangesView(
                files: e.files,
                base: session.row(thread)?.cwd ?? '',
                onUndo: onUndo,
                onOpen: (f) => onReview(e.files, 'Changes', f?.path),
              ),
              EntryKind.error => _error(t),
              EntryKind.event => _between(
                t,
                e.tag == 'compact' ? 'The conversation was summed up' : e.text,
              ),
              EntryKind.handover => _between(t, 'Handed over to ${e.tag}'),
              EntryKind.trimmed => _between(
                t,
                'What came before is on the desktop',
              ),
            },
          ),
        ),
      ),
    );
  }

  Widget _between(Tones t, String text) => Row(
    children: [
      Expanded(child: Divider(color: t.line)),
      Flexible(
        flex: 4,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: t.dim),
          ),
        ),
      ),
      Expanded(child: Divider(color: t.line)),
    ],
  );

  Widget _error(Tones t) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: ShapeDecoration(color: t.soft(t.bad), shape: squircle(18)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(LucideIcons.circleAlert, size: 17, color: t.bad),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: SelectableText(
            entry.text,
            style: const TextStyle(fontSize: 14.5, height: 1.45),
          ),
        ),
      ],
    ),
  );

  Widget _answers(Tones t) => Container(
    padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
    decoration: ShapeDecoration(
      color: t.side,
      shape: squircle(20, side: BorderSide(color: t.line)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, a) in entry.answers.indexed) ...[
          if (i > 0) const SizedBox(height: 12),
          Text(
            a.question,
            style: TextStyle(fontSize: 14, height: 1.4, color: t.muted),
          ),
          const SizedBox(height: 3),
          Text(
            a.answer.isEmpty ? 'No answer' : a.answer,
            style: const TextStyle(
              fontSize: 15,
              height: 1.4,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    ),
  );

  Widget _reply(BuildContext context, Tones t) {
    final e = entry;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, b) in e.blocks.indexed) ...[
                if (i > 0) const SizedBox(height: 8),
                switch (b.kind) {
                  BlockKind.text => Markdown(
                    b.text,
                    onFile: onFile,
                    picture: (p) => Align(
                      alignment: Alignment.centerLeft,
                      child: DesktopPicture(
                        session: session,
                        thread: thread,
                        path: p,
                        height: 320,
                      ),
                    ),
                  ),
                  BlockKind.code => CodeBlock(code: b.text, language: b.lang),
                  BlockKind.live =>
                    b.open
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                const Pulse(),
                                const SizedBox(width: 10),
                                Text(
                                  'Drawing…',
                                  style: TextStyle(color: t.muted),
                                ),
                              ],
                            ),
                          )
                        : SelectionContainer.disabled(
                            child: LiveBlock(
                              session: session,
                              thread: thread,
                              source: b.text,
                              locked: !live,
                              onSay: onSay,
                            ),
                          ),
                },
              ],
            ],
          ),
        ),
        if (closes) _actions(context, t),
      ],
    );
  }

  Widget _actions(BuildContext context, Tones t) {
    final e = entry;
    String text() => plainReply(text: e.text);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Transform.translate(
        offset: const Offset(-10, 0),
        child: Row(
          children: [
            IconBtn(
              LucideIcons.copy,
              label: 'Copy',
              box: 38,
              size: 17,
              color: t.dim,
              onTap: () => copy(context, text()),
            ),
            ValueListenableBuilder(
              valueListenable: Mouth.reading,
              builder: (context, at, _) => IconBtn(
                at == e.key ? LucideIcons.square : LucideIcons.volume2,
                label: at == e.key ? 'Stop reading' : 'Read aloud',
                box: 38,
                size: 17,
                color: at == e.key ? t.accent : t.dim,
                onTap: () async {
                  HapticFeedback.selectionClick();
                  final ok = await Mouth.toggle(e.key, e.text);
                  if (!ok && context.mounted) {
                    say(context, 'This phone can’t read aloud');
                  }
                },
              ),
            ),
            Builder(
              builder: (context) => IconBtn(
                LucideIcons.share,
                label: 'Share',
                box: 38,
                size: 17,
                color: t.dim,
                onTap: () => share(context, text()),
              ),
            ),
            if (e.fork case final at?)
              IconBtn(
                LucideIcons.gitFork,
                label: 'Fork from here',
                box: 38,
                size: 17,
                color: t.dim,
                onTap: () => onFork(at),
              ),
            const SizedBox(width: 6),
            if (e.at > 0)
              Text(
                clock(context, e.at),
                style: TextStyle(fontSize: 12.5, color: t.dim),
              ),
          ],
        ),
      ),
    );
  }
}

/// What a form of a live block sends along is for the agent, not for reading.
final _form = RegExp(r'\n*```openui-action\n[\s\S]*?```');

class _User extends StatefulWidget {
  const _User({
    required this.session,
    required this.thread,
    required this.entry,
    required this.onReuse,
  });
  final Session session;
  final String thread;
  final Entry entry;
  final void Function(String text) onReuse;
  @override
  State<_User> createState() => _UserState();
}

class _UserState extends State<_User> {
  bool _all = false;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, e = widget.entry;
    final text = e.text.replaceAll(_form, '').trim();
    final long = text.length > 700 || '\n'.allMatches(text).length > 14;
    final note = [
      if (e.pending) 'Waiting',
      if (e.steered) 'Steered',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (e.images.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6, left: 48),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final i in e.images)
                  DesktopPicture(
                    session: widget.session,
                    thread: widget.thread,
                    path: i,
                    height: e.images.length > 1 ? 130 : 210,
                  ),
              ],
            ),
          ),
        if (text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 44),
            child: Tap(
              scale: 0.99,
              onTap: long ? () => setState(() => _all = !_all) : null,
              onLongPress: () => showActions(context, 'Your message', [
                (LucideIcons.copy, 'Copy', () => copy(context, text)),
                (
                  LucideIcons.pencilLine,
                  'Write it again',
                  () => widget.onReuse(text),
                ),
                (LucideIcons.share, 'Share', () => share(context, text)),
              ]),
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 11),
                decoration: ShapeDecoration(color: t.said, shape: squircle(22)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text,
                      maxLines: long && !_all ? 12 : null,
                      overflow: long && !_all ? TextOverflow.ellipsis : null,
                      style: const TextStyle(
                        fontSize: 16,
                        height: 1.45,
                        letterSpacing: -0.1,
                      ),
                    ),
                    if (long)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(
                          _all ? 'Less' : 'More',
                          style: TextStyle(fontSize: 13.5, color: t.accent),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5, right: 4),
            child: Text(note, style: TextStyle(fontSize: 12.5, color: t.dim)),
          ),
      ],
    );
  }
}
