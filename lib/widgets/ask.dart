import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../session.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';
import 'common.dart';

/// What an agent wants to know, with its answers. The same in the thread and in the list.
class AskCard extends StatefulWidget {
  const AskCard({
    super.key,
    required this.session,
    required this.thread,
    required this.ask,
    this.header,
    this.margin = EdgeInsets.zero,
  });
  final Session session;
  final String thread;
  final Ask ask;
  final Widget? header;
  final EdgeInsets margin;
  @override
  State<AskCard> createState() => _AskCardState();
}

class _AskCardState extends State<AskCard> {
  late Set<int> _ticked = _asTicked();
  int? _busy;

  Set<int> _asTicked() => {
    for (final (i, o) in widget.ask.options.indexed)
      if (o.checked) i,
  };

  @override
  void didUpdateWidget(AskCard old) {
    super.didUpdateWidget(old);
    if (old.ask.id != widget.ask.id ||
        old.ask.question != widget.ask.question) {
      _ticked = _asTicked();
      _busy = null;
    }
  }

  Future<void> _do(int i, Future<bool> Function() f) async {
    if (_busy != null) return;
    HapticFeedback.lightImpact();
    setState(() => _busy = i);
    final ok = await attempt(context, f);
    if (!mounted) return;
    if (ok == false) say(context, 'The question has changed');
    if (ok == true) {
      // The next look at the thread takes it away; if it stays, it may be answered again.
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _tap(int i, AskOption o) async {
    final d = widget.session.desktop, a = widget.ask;
    if (o.input) {
      final t = await askText(
        context,
        title: a.question,
        hint: 'Your answer',
        action: 'Send',
        lines: 3,
      );
      if (t == null) return;
      return _do(i, () => d.answerText(thread: widget.thread, text: t));
    }
    if (a.multi && !o.submit) {
      HapticFeedback.selectionClick();
      return setState(
        () => _ticked.contains(i) ? _ticked.remove(i) : _ticked.add(i),
      );
    }
    if (a.multi) {
      return _do(
        i,
        () => d.answerChoices(
          thread: widget.thread,
          indices: _ticked.toList()..sort(),
        ),
      );
    }
    return _do(i, () => d.answerChoice(thread: widget.thread, index: i));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones, a = widget.ask;
    // Yes and no, in a few words: buttons. Anything else is a list to read.
    final short =
        !a.multi &&
        a.options.length <= 4 &&
        a.options.every((o) => o.desc.isEmpty);
    return Container(
      margin: widget.margin,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: ShapeDecoration(
        color: t.surface,
        shape: squircle(
          24,
          side: BorderSide(color: t.warn.withValues(alpha: 0.4)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.header != null) ...[
            widget.header!,
            const SizedBox(height: 12),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  LucideIcons.messageCircleQuestionMark,
                  size: 17,
                  color: t.warn,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  a.question,
                  style: const TextStyle(
                    fontSize: 15.5,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          if (a.detail.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              constraints: const BoxConstraints(maxHeight: 180),
              decoration: ShapeDecoration(color: t.back, shape: squircle(14)),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Text(
                  a.detail.join('\n'),
                  style: mono.copyWith(color: t.muted),
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (short &&
              a.options.length == 2 &&
              a.options.every((o) => o.label.length < 14 && !o.input))
            Row(
              children: [
                // The likely one under the thumb.
                Expanded(child: _option(t, 1, a.options[1], short)),
                const SizedBox(width: 10),
                Expanded(child: _option(t, 0, a.options[0], short)),
              ],
            )
          else
            for (final (i, o) in a.options.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              _option(t, i, o, short),
            ],
        ],
      ),
    );
  }

  Widget _option(Tones t, int i, AskOption o, bool short) {
    final main = short ? i == 0 : o.submit;
    final ticked = widget.ask.multi && _ticked.contains(i);
    final off = widget.ask.multi && o.submit && _ticked.isEmpty;
    final ink = off
        ? t.dim
        : main
        ? t.onAccent
        : t.text;
    final middle = (short || o.submit) && !o.input;
    final dim = _busy != null && _busy != i;
    return Tap(
      onTap: _busy != null || off ? null : () => _tap(i, o),
      scale: 0.98,
      child: AnimatedOpacity(
        opacity: dim ? 0.45 : 1,
        duration: const Duration(milliseconds: 150),
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: ShapeDecoration(
            color: main && !off
                ? t.accent
                : ticked
                ? t.active
                : t.hover.withValues(alpha: 0.6),
            shape: squircle(
              16,
              side: ticked ? BorderSide(color: t.accent) : BorderSide.none,
            ),
          ),
          child: Row(
            mainAxisAlignment: middle
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              if (widget.ask.multi && !o.submit && !o.input) ...[
                Icon(
                  ticked ? LucideIcons.squareCheck : LucideIcons.square,
                  size: 18,
                  color: ticked ? t.accent : t.dim,
                ),
                const SizedBox(width: 12),
              ],
              Flexible(
                fit: middle ? FlexFit.loose : FlexFit.tight,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      o.label,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.3,
                        fontWeight: main ? FontWeight.w600 : FontWeight.w500,
                        color: ink,
                      ),
                    ),
                    if (o.desc.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        o.desc,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: main ? ink.withValues(alpha: 0.75) : t.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_busy == i) ...[
                if (middle) const SizedBox(width: 10),
                Pulse(color: main ? t.onAccent : t.accent),
              ] else if (o.input)
                Icon(LucideIcons.pencilLine, size: 16, color: t.dim),
            ],
          ),
        ),
      ),
    );
  }
}
