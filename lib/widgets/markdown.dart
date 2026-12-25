import 'package:flutter/gestures.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'code.dart';
import 'common.dart';

/// Looks like a file of the project: `src/main.rs`, `main.rs:12`.
final _path = RegExp(
  r'^(~|\.{1,2})?/?[\w@.+()\[\]-]+(/[\w@.+()\[\]-]+)*(\.[A-Za-z][\w]{0,8}|/)(:\d+(-\d+)?)?$',
);
bool looksLikeFile(String s) =>
    s.length < 200 &&
    _path.hasMatch(s) &&
    (s.contains('/') || !RegExp(r'^\d|\.(com|org|net|io|dev)$').hasMatch(s));

/// A reply's text, as agents write it.
class Markdown extends StatefulWidget {
  const Markdown(
    this.text, {
    super.key,
    this.onFile,
    this.picture,
    this.color,
    this.size = 16,
  });
  final String text;
  final void Function(String path)? onFile;

  /// A picture of the desktop's.
  final Widget Function(String path)? picture;
  final Color? color;
  final double size;
  @override
  State<Markdown> createState() => _MarkdownState();
}

class _MarkdownState extends State<Markdown> {
  final _taps = <TapGestureRecognizer>[];
  List<md.Node>? _nodes;

  void _free() {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
  }

  @override
  void didUpdateWidget(Markdown old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _nodes = null;
  }

  @override
  void dispose() {
    _free();
    super.dispose();
  }

  late Tones _t;
  TextStyle get _base => TextStyle(
    fontSize: widget.size,
    height: 1.55,
    letterSpacing: -0.1,
    color: widget.color ?? _t.text,
  );

  @override
  Widget build(BuildContext context) {
    _t = context.tones;
    _free();
    _nodes ??= md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    ).parse(widget.text);
    return _column(_nodes!);
  }

  Widget _column(List<md.Node> nodes, {double gap = 12}) {
    final l = <Widget>[];
    for (final n in nodes) {
      final w = _block(n);
      if (w == null) continue;
      if (l.isNotEmpty) {
        final head = n is md.Element && RegExp(r'^h\d$').hasMatch(n.tag);
        l.add(SizedBox(height: head ? gap + 8 : gap));
      }
      l.add(w);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: l,
    );
  }

  Widget? _block(md.Node n) {
    if (n is! md.Element) {
      return n.textContent.trim().isEmpty ? null : _text([n], _base);
    }
    switch (n.tag) {
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        final size = switch (n.tag) {
          'h1' => 1.4,
          'h2' => 1.22,
          'h3' => 1.08,
          _ => 1.0,
        };
        return _text(
          n.children ?? const [],
          _base.copyWith(
            fontSize: widget.size * size,
            height: 1.35,
            letterSpacing: -0.3,
            fontWeight: FontWeight.w600,
          ),
        );
      case 'p':
        final only = n.children?.singleOrNull;
        if (only is md.Element && only.tag == 'img') return _image(only);
        return _text(n.children ?? const [], _base);
      case 'pre':
        final code = n.children?.firstOrNull;
        final lang = code is md.Element
            ? code.attributes['class']?.replaceFirst('language-', '') ?? ''
            : '';
        return CodeBlock(
          code: n.textContent.replaceFirst(RegExp(r'\n$'), ''),
          language: lang,
        );
      case 'blockquote':
        return Container(
          padding: const EdgeInsets.fromLTRB(14, 2, 0, 2),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: _t.border, width: 3)),
          ),
          child: _column(n.children ?? const [], gap: 8),
        );
      case 'ul' || 'ol':
        return _list(n);
      case 'hr':
        return Divider(color: _t.line, height: 9);
      case 'table':
        return _table(n);
      case 'img':
        return _image(n);
      default:
        return n.children == null ? null : _column(n.children!);
    }
  }

  Widget _list(md.Element list) {
    final items = [
      for (final c in list.children ?? const <md.Node>[])
        if (c is md.Element && c.tag == 'li') c,
    ];
    final first = int.tryParse(list.attributes['start'] ?? '') ?? 1;
    // One long item: all get room.
    final loose = items.any((i) => i.textContent.length > 140);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, item) in items.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : (loose ? 8 : 4)),
            child: _item(item, list.tag == 'ol' ? '${first + i}.' : null),
          ),
      ],
    );
  }

  Widget _item(md.Element item, String? number) {
    final inline = <md.Node>[];
    final parts = <Widget>[];
    void flush() {
      if (inline.any((n) => n.textContent.trim().isNotEmpty)) {
        parts.add(_text([...inline], _base));
      }
      inline.clear();
    }

    md.Element? box;
    void take(List<md.Node> l) {
      for (final c in l) {
        if (c is md.Element && c.tag == 'input') {
          box = c;
        } else if (c is md.Element && _blocks.contains(c.tag)) {
          if (c.tag == 'p') {
            flush();
            take(c.children ?? const []);
            flush();
          } else {
            flush();
            final w = _block(c);
            if (w != null) parts.add(w);
          }
        } else {
          inline.add(c);
        }
      }
    }

    take(item.children ?? const []);
    flush();
    final line = widget.size * 1.55;
    final Widget sign;
    if (box != null) {
      final on = box!.attributes.containsKey('checked');
      sign = Icon(
        on ? LucideIcons.squareCheck : LucideIcons.square,
        size: 17,
        color: on ? _t.accent : _t.dim,
      );
    } else if (number != null) {
      sign = Text(
        number,
        style: _base.copyWith(
          color: _t.muted,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    } else {
      sign = Container(
        width: 5,
        height: 5,
        decoration: BoxDecoration(color: _t.dim, shape: BoxShape.circle),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: number == null ? 20 : 26,
            minHeight: line,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            child: sign,
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, p) in parts.indexed) ...[
                if (i > 0) const SizedBox(height: 6),
                p,
              ],
            ],
          ),
        ),
      ],
    );
  }

  static const _blocks = {
    'p',
    'ul',
    'ol',
    'pre',
    'blockquote',
    'table',
    'hr',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
  };

  Widget _table(md.Element table) {
    final rows = <TableRow>[];
    void row(md.Element tr, bool head) {
      rows.add(
        TableRow(
          decoration: BoxDecoration(
            color: head ? _t.surface : null,
            border: rows.isEmpty
                ? null
                : Border(top: BorderSide(color: _t.line)),
          ),
          children: [
            for (final c in tr.children ?? const <md.Node>[])
              if (c is md.Element)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 9,
                    ),
                    child: _text(
                      c.children ?? const [],
                      _base.copyWith(
                        fontSize: widget.size - 1.5,
                        height: 1.4,
                        fontWeight: head ? FontWeight.w600 : null,
                      ),
                      align: switch (c.attributes['align']) {
                        'right' => TextAlign.right,
                        'center' => TextAlign.center,
                        _ => TextAlign.left,
                      },
                    ),
                  ),
                ),
          ],
        ),
      );
    }

    for (final part in table.children ?? const <md.Node>[]) {
      if (part is! md.Element) continue;
      for (final tr in part.children ?? const <md.Node>[]) {
        if (tr is md.Element) row(tr, part.tag == 'thead');
      }
    }
    if (rows.isEmpty) return const SizedBox();
    final most = rows
        .map((r) => r.children.length)
        .reduce((a, b) => a > b ? a : b);
    for (final (i, r) in rows.indexed) {
      if (r.children.length < most) {
        rows[i] = TableRow(
          decoration: r.decoration,
          children: [
            ...r.children,
            for (var n = r.children.length; n < most; n++) const SizedBox(),
          ],
        );
      }
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          shape: squircle(16, side: BorderSide(color: _t.line)),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            children: rows,
          ),
        ),
      ),
    );
  }

  Widget _image(md.Element img) {
    final src = img.attributes['src'] ?? '', alt = img.attributes['alt'] ?? '';
    // One from the internet isn't fetched by itself: that would tell its server about the reader.
    if (src.startsWith('http') || widget.picture == null) {
      return _text([
        md.Element('a', [md.Text(alt.isEmpty ? src : alt)])
          ..attributes['href'] = src,
      ], _base);
    }
    return widget.picture!(Uri.decodeFull(src.replaceFirst('file://', '')));
  }

  Widget _text(List<md.Node> nodes, TextStyle style, {TextAlign? align}) =>
      Text.rich(
        TextSpan(style: style, children: _spans(nodes, style)),
        textAlign: align,
      );

  List<InlineSpan> _spans(List<md.Node> nodes, TextStyle style) => [
    for (final n in nodes) ..._span(n, style),
  ];

  List<InlineSpan> _span(md.Node n, TextStyle style, [GestureRecognizer? tap]) {
    if (n is! md.Element) {
      return [
        TextSpan(
          text: n.textContent.replaceAll('\n', ' '),
          style: style,
          recognizer: tap,
        ),
      ];
    }
    List<InlineSpan> inner(TextStyle s, [GestureRecognizer? r]) => [
      for (final c in n.children ?? const <md.Node>[]) ..._span(c, s, r ?? tap),
    ];
    switch (n.tag) {
      case 'strong':
        return inner(style.copyWith(fontWeight: FontWeight.w600));
      case 'em':
        return inner(style.copyWith(fontStyle: FontStyle.italic));
      case 'del':
        return inner(style.copyWith(decoration: TextDecoration.lineThrough));
      case 'br':
        return [const TextSpan(text: '\n')];
      case 'code':
        final code = n.textContent;
        final file =
            widget.onFile != null && tap == null && looksLikeFile(code);
        return [
          TextSpan(
            text: code,
            style: style.copyWith(
              fontFamily: 'GeistMono',
              fontFamilyFallback: mono.fontFamilyFallback,
              fontSize: (style.fontSize ?? 16) * 0.875,
              letterSpacing: 0,
              color: file ? _t.accent : _t.palette[6],
              backgroundColor: _t.hover.withValues(alpha: 0.7),
            ),
            recognizer: file ? _onTap(() => widget.onFile!(code)) : tap,
          ),
        ];
      case 'a':
        final href = n.attributes['href'] ?? '';
        final web = RegExp(r'^(https?|mailto):').hasMatch(href);
        return inner(
          style.copyWith(color: _t.accent),
          _onTap(() {
            if (web || widget.onFile == null) {
              openUrl(context, href);
            } else {
              widget.onFile!(Uri.decodeFull(href.replaceFirst('file://', '')));
            }
          }),
        );
      case 'img':
        final alt = n.attributes['alt'] ?? '';
        return [
          TextSpan(
            text: alt.isEmpty ? n.attributes['src'] : alt,
            style: style.copyWith(color: _t.accent),
            recognizer: _onTap(
              () => openUrl(context, n.attributes['src'] ?? ''),
            ),
          ),
        ];
      default:
        return inner(style);
    }
  }

  TapGestureRecognizer _onTap(VoidCallback f) {
    final r = TapGestureRecognizer()..onTap = f;
    _taps.add(r);
    return r;
  }
}
