import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api/types.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/steps.dart';

/// Changes to read, file by file. A line can be answered: the remark goes into the message being written.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({
    super.key,
    required this.title,
    required this.files,
    this.at,
    this.onRemark,
    this.base = '',
  });
  final String base;
  final String title;
  final List<FileChange> files;

  /// Begins with this one.
  final String? at;
  final void Function(String text)? onRemark;
  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  late final _rows = [for (final f in widget.files) diffRows(patch: f.patch)];
  late final _shut = <int>{
    // Of many, the long ones wait.
    for (final (i, f) in widget.files.indexed)
      if (widget.at != null
          ? f.path != widget.at
          : widget.files.length > 3 && _rows[i].length > 150)
        i,
  };
  final _remarks = <(int, int), String>{};

  Future<void> _remark(int file, int row) async {
    final r = _rows[file][row], path = widget.files[file].path;
    HapticFeedback.selectionClick();
    final t = await askText(
      context,
      title: 'Remark on ${folderName(path)}${r.line > 0 ? ':${r.line}' : ''}',
      note: r.text.trim(),
      value: _remarks[(file, row)] ?? '',
      hint: 'What should be different?',
      action: 'Add to the message',
      lines: 3,
    );
    if (t != null && mounted) setState(() => _remarks[(file, row)] = t);
  }

  void _use() {
    final keys = _remarks.keys.toList()
      ..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
    final text = [
      for (final k in keys)
        () {
          final r = _rows[k.$1][k.$2],
              path = within(widget.files[k.$1].path, widget.base);
          return '`$path${r.line > 0 ? ':${r.line}' : ''}`\n> ${r.text.trim()}\n${_remarks[k]}';
        }(),
    ].join('\n\n');
    widget.onRemark!(text);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones, pad = MediaQuery.paddingOf(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: TopBar(
        title: widget.title,
        subtitle: widget.files.length == 1
            ? 'One file'
            : '${widget.files.length} files',
        actions: [
          const SizedBox(width: 14),
          Counts(
            added: widget.files.fold(0, (n, f) => n + f.added),
            removed: widget.files.fold(0, (n, f) => n + f.removed),
          ),
          const SizedBox(width: 14),
        ],
      ),
      body: Builder(
        builder: (context) => CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.only(
                top: MediaQuery.paddingOf(context).top + 6,
              ),
            ),
            for (final (i, f) in widget.files.indexed) ...[
              SliverToBoxAdapter(child: _head(t, i, f)),
              if (!_shut.contains(i))
                _rows[i].isEmpty
                    ? SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                          child: Text(
                            'The desktop has no lines of this change',
                            style: TextStyle(color: t.dim),
                          ),
                        ),
                      )
                    : SliverList.builder(
                        itemCount: _rows[i].length,
                        itemBuilder: (_, n) => _row(t, i, n),
                      ),
            ],
            SliverPadding(padding: EdgeInsets.only(bottom: 100 + pad.bottom)),
          ],
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _remarks.isEmpty
          ? null
          : FilledButton.icon(
              icon: const Icon(LucideIcons.messageSquarePlus, size: 18),
              label: Text(
                _remarks.length == 1
                    ? 'Use one remark'
                    : 'Use ${_remarks.length} remarks',
              ),
              onPressed: _use,
            ),
    );
  }

  Widget _head(Tones t, int i, FileChange f) {
    final shut = _shut.contains(i);
    return Tap(
      scale: 0.99,
      onTap: () => setState(() => shut ? _shut.remove(i) : _shut.add(i)),
      onLongPress: () => copy(context, f.path),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: ShapeDecoration(
          color: t.surface,
          shape: squircle(18, side: BorderSide(color: t.line)),
        ),
        child: Row(
          children: [
            AnimatedRotation(
              turns: shut ? 0 : 0.25,
              duration: const Duration(milliseconds: 160),
              child: Icon(LucideIcons.chevronRight, size: 16, color: t.dim),
            ),
            const SizedBox(width: 10),
            Expanded(child: PathText(f.path, size: 14.5, base: widget.base)),
            const SizedBox(width: 10),
            Counts(added: f.added, removed: f.removed),
          ],
        ),
      ),
    );
  }

  Widget _row(Tones t, int file, int n) {
    final r = _rows[file][n];
    if (r.kind == RowKind.hunk || r.kind == RowKind.note) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 5, 14, 5),
        color: t.accent.withValues(alpha: 0.07),
        child: Text(
          r.text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: mono.copyWith(fontSize: 11.5, color: t.dim),
        ),
      );
    }
    final (mark, color) = switch (r.kind) {
      RowKind.added => ('+', t.good),
      RowKind.removed => ('−', t.bad),
      _ => (' ', null),
    };
    final said = _remarks[(file, n)];
    return InkWell(
      onTap: widget.onRemark == null ? null : () => _remark(file, n),
      onLongPress: () => copy(context, r.text),
      child: ColoredBox(
        color: color?.withValues(alpha: 0.1) ?? Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 1, 12, 1),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 38,
                    child: Text(
                      r.line > 0 ? '${r.line}' : '',
                      textAlign: TextAlign.right,
                      style: mono.copyWith(fontSize: 11.5, color: t.dim),
                    ),
                  ),
                  SizedBox(
                    width: 20,
                    child: Text(
                      mark,
                      textAlign: TextAlign.center,
                      style: mono.copyWith(color: color),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      r.text,
                      style: mono.copyWith(
                        color: r.kind == RowKind.same ? t.muted : t.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (said != null)
              Container(
                margin: const EdgeInsets.fromLTRB(62, 4, 14, 8),
                padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                decoration: ShapeDecoration(
                  color: t.active,
                  shape: squircle(14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(said, style: const TextStyle(fontSize: 14)),
                    ),
                    IconBtn(
                      LucideIcons.x,
                      label: 'Remove remark',
                      box: 30,
                      size: 15,
                      onTap: () => setState(() => _remarks.remove((file, n))),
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
