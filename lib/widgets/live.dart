import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../session.dart';
import '../theme.dart';
import 'code.dart';
import 'common.dart';

/// A block an agent drew: buttons, forms, charts. The desktop's own page shows it, in the app's colours.
class LiveBlock extends StatefulWidget {
  const LiveBlock({
    super.key,
    required this.session,
    required this.thread,
    required this.source,
    required this.locked,
    required this.onSay,
  });
  final Session session;
  final String thread, source;

  /// It is still being written, or was answered already.
  final bool locked;

  /// What a button in it says to the agent.
  final void Function(String text) onSay;
  @override
  State<LiveBlock> createState() => _LiveBlockState();
}

class _LiveBlockState extends State<LiveBlock>
    with AutomaticKeepAliveClientMixin {
  WebViewController? _web;
  double _height = 90;
  bool _ready = false, _bad = false;
  Tones? _tones;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final had = _tones;
    _tones = context.tones;
    if (had == null) {
      _start();
    } else if (!identical(had, _tones)) {
      _paint();
    }
  }

  void _start() {
    final access = widget.session.desktop.webAccess();
    if (access == null || WebViewPlatform.instance == null) {
      _bad = true;
      return;
    }
    final page = Uri.parse('${access.base}/openui/');
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'ReactNativeWebView',
        onMessageReceived: (m) => _heard(m.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          // The page holds the key to the desktop: it goes nowhere else.
          onNavigationRequest: (r) {
            final u = Uri.tryParse(r.url);
            if (u?.origin == page.origin && u!.path.startsWith('/openui/')) {
              return NavigationDecision.navigate;
            }
            if (r.isMainFrame && mounted) openUrl(context, r.url);
            return NavigationDecision.prevent;
          },
          onWebResourceError: (e) {
            if (e.isForMainFrame ?? false) _fail();
          },
        ),
      )
      ..loadRequest(page);
  }

  void _fail() {
    if (mounted) setState(() => _bad = true);
  }

  void _heard(String text) {
    final Object? m;
    try {
      m = jsonDecode(text);
    } on FormatException {
      return;
    }
    if (m is! Map || !mounted) return;
    switch (m['type']) {
      case 'ready':
        _ready = true;
        _paint();
        _mount();
      case 'height':
        final h = m['h'] as num?;
        if (h != null && (h - _height).abs() > 0.5) {
          setState(() => _height = h.toDouble().clamp(20, 4000));
        }
      case 'action':
        final said = m['text'];
        if (said is String && said.isNotEmpty) widget.onSay(said);
      case 'open':
        if (m['url'] case final String u) openUrl(context, u);
      case 'invalid':
        _fail();
    }
  }

  void _paint() {
    if (!_ready) return;
    final t = _tones!;
    String c(Color c) =>
        '#${(c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
    final v = {
      '--bg': c(t.back),
      '--fg': c(t.text),
      '--border': c(t.border),
      '--ui-sidebar': c(t.side),
      '--ui-surface': c(t.surface),
      '--ui-hover': c(t.hover),
      '--ui-active': c(t.active),
      '--ui-line': c(t.line),
      '--muted-text': c(t.muted),
      '--dim-text': c(t.dim),
      '--accent': c(t.accent),
      '--accent-dim': '${c(t.accent)}26',
      '--ui-success': c(t.good),
      '--ui-error': c(t.bad),
      '--ansi-red': c(t.palette[1]),
      '--ansi-green': c(t.palette[2]),
      '--ansi-yellow': c(t.palette[3]),
      '--ansi-blue': c(t.palette[4]),
      '--ansi-magenta': c(t.palette[5]),
      '--ansi-cyan': c(t.palette[6]),
    };
    _web?.runJavaScript(
      'for (const [k, v] of Object.entries(${jsonEncode(v)})) document.documentElement.style.setProperty(k, v)',
    );
  }

  void _mount() {
    final a = widget.session.desktop.webAccess();
    if (!_ready || a == null) return;
    _web?.runJavaScript(
      'tvMount(${jsonEncode(widget.source)}, ${widget.locked}, "0", ${jsonEncode({'token': a.token, 'thread': widget.thread})})',
    );
  }

  @override
  void didUpdateWidget(LiveBlock old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source || old.locked != widget.locked) _mount();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_bad) return CodeBlock(code: widget.source, language: 'openui');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 160),
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: _height,
          child: WebViewWidget(controller: _web!),
        ),
      ),
    );
  }
}
