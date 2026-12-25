import 'package:material_ui/material_ui.dart';
import 'package:re_highlight/languages/all.dart';
import 'package:re_highlight/re_highlight.dart';

import '../theme.dart';
import 'common.dart';

final _highlight = Highlight()..registerLanguages(builtinAllLanguages);

/// What files are called that aren't called by their language.
const _named = {
  'rs': 'rust',
  'py': 'python',
  'js': 'javascript',
  'jsx': 'javascript',
  'mjs': 'javascript',
  'ts': 'typescript',
  'tsx': 'typescript',
  'kt': 'kotlin',
  'kts': 'kotlin',
  'rb': 'ruby',
  'sh': 'bash',
  'zsh': 'bash',
  'shell': 'bash',
  'console': 'bash',
  'yml': 'yaml',
  'toml': 'ini',
  'md': 'markdown',
  'html': 'xml',
  'svg': 'xml',
  'vue': 'xml',
  'plist': 'xml',
  'h': 'c',
  'cc': 'cpp',
  'hpp': 'cpp',
  'cs': 'csharp',
  'jsonc': 'json',
  'json5': 'json',
  'lock': 'ini',
};

/// The language of a file, by its name.
String languageOf(String path) {
  final n = folderName(path).split(':').first.toLowerCase();
  if (n == 'dockerfile' || n == 'makefile') return n;
  return n.contains('.') ? n.split('.').last : '';
}

/// Colours for code: the terminal's, as on the desktop.
TextSpan colored(Tones t, String code, String language, TextStyle base) {
  final l = _named[language.toLowerCase()] ?? language.toLowerCase();
  if (code.length > 40000 || _highlight.getLanguage(l) == null) {
    return TextSpan(text: code, style: base);
  }
  final p = t.palette;
  TextStyle c(Color c) => TextStyle(color: c);
  final render = TextSpanRenderer(base, {
    'comment': c(t.dim),
    'quote': c(t.dim),
    'keyword': c(p[5]),
    'selector-tag': c(p[5]),
    'doctag': c(p[5]),
    'section': c(p[4]),
    'title': c(p[4]),
    'title.class_': c(p[3]),
    'title.function_': c(p[4]),
    'name': c(p[4]),
    'type': c(p[3]),
    'built_in': c(p[6]),
    'literal': c(p[3]),
    'number': c(p[3]),
    'attr': c(p[6]),
    'attribute': c(p[6]),
    'variable': c(p[1]),
    'template-variable': c(p[1]),
    'string': c(p[2]),
    'regexp': c(p[2]),
    'symbol': c(p[6]),
    'bullet': c(p[6]),
    'link': c(p[4]),
    'meta': c(t.muted),
    'addition': c(t.good),
    'deletion': c(t.bad),
    'emphasis': const TextStyle(fontStyle: FontStyle.italic),
    'strong': const TextStyle(fontWeight: FontWeight.w600),
  });
  try {
    _highlight.highlight(code: code, language: l).render(render);
    return render.span ?? TextSpan(text: code, style: base);
  } catch (_) {
    return TextSpan(text: code, style: base);
  }
}

/// A piece of code in a reply.
class CodeBlock extends StatefulWidget {
  const CodeBlock({super.key, required this.code, this.language = ''});
  final String code, language;
  @override
  State<CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<CodeBlock> {
  TextSpan? _span;
  Tones? _for;
  bool _wrap = false, _all = false;
  static const _many = 36;

  @override
  void didUpdateWidget(CodeBlock old) {
    super.didUpdateWidget(old);
    if (old.code != widget.code || old.language != widget.language) {
      _span = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    final lines = widget.code.split('\n');
    final long = lines.length > _many + 8 && !_all;
    if (_span == null || !identical(_for, t)) {
      _for = t;
      _span = colored(
        t,
        long ? lines.take(_many).join('\n') : widget.code,
        widget.language,
        mono.copyWith(color: t.text),
      );
    }
    final text = Text.rich(_span!, softWrap: _wrap);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        color: t.side,
        shape: squircle(18, side: BorderSide(color: t.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectionContainer.disabled(
            child: Padding(
              padding: const EdgeInsets.only(left: 14, right: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.language.isEmpty ? 'text' : widget.language,
                      style: mono.copyWith(fontSize: 12, color: t.dim),
                    ),
                  ),
                  IconBtn(
                    LucideIcons.textWrap,
                    label: 'Wrap lines',
                    box: 38,
                    size: 16,
                    color: _wrap ? t.accent : t.dim,
                    onTap: () => setState(() => _wrap = !_wrap),
                  ),
                  IconBtn(
                    LucideIcons.copy,
                    label: 'Copy code',
                    box: 38,
                    size: 16,
                    color: t.dim,
                    onTap: () => copy(context, widget.code),
                  ),
                ],
              ),
            ),
          ),
          _wrap
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: text,
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: text,
                ),
          if (long)
            Tap(
              onTap: () => setState(() {
                _all = true;
                _span = null;
              }),
              child: Container(
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: t.line)),
                ),
                child: Text(
                  '${lines.length - _many} more lines',
                  style: TextStyle(fontSize: 13.5, color: t.muted),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
