import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart';

import '../app.dart';
import '../session.dart';
import '../src/rust/api/desktop.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'terminals.dart';

/// A terminal of the desktop. While it is shown here it has the phone's size.
class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key, required this.session, required this.row});
  final Session session;
  final TerminalRow row;
  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen>
    with WidgetsBindingObserver {
  late Terminal _term = _new();
  final _select = TerminalController(
    pointerInputs: const PointerInputs({PointerInput.tap, PointerInput.scroll}),
  );
  final _focus = FocusNode();
  TerminalLink? _link;
  StreamSubscription<TermEvent>? _sub;
  late String _name = widget.row.label;
  bool _drawing = false, _shown = false, _offline = false, _closed = false;
  bool _ctrl = false, _alt = false;
  double? _pinch;
  int _fingers = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _select.addListener(_redraw);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _link?.close();
    _select.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _link?.wake();
  }

  Terminal _new() => Terminal(
    maxLines: 10000,
    onOutput: _typed,
    onResize: (cols, rows, _, _) => _size(cols, rows),
  );

  void _size(int cols, int rows) {
    if (cols < 2 || rows < 2 || _drawing) return;
    if (_link case final l?) return l.resize(cols: cols, rows: rows);
    // The first size is known: now it can be drawn right from the start.
    final l = _link = TerminalLink.open(
      desktop: widget.session.desktop,
      id: widget.row.id,
      cols: cols,
      rows: rows,
    );
    _sub = l.events().listen(_heard);
  }

  void _heard(TermEvent e) {
    if (!mounted) return;
    switch (e.kind) {
      case TermKind.screen:
        final t = _new();
        _drawing = true;
        if (e.cols > 0 && e.rows > 0) t.resize(e.cols, e.rows);
        t.write(e.text);
        _drawing = false;
        setState(() {
          _term = t;
          _shown = true;
          _offline = false;
        });
      case TermKind.output:
        // What a program asks the terminal is answered by the desktop's.
        _drawing = true;
        _term.write(e.text);
        _drawing = false;
        if (_offline) setState(() => _offline = false);
      case TermKind.offline:
        setState(() => _offline = true);
      case TermKind.closed:
        setState(() => _closed = true);
    }
  }

  void _typed(String s) {
    if (_drawing) return;
    var out = s;
    if (_ctrl && s.length == 1) {
      final c = s.toUpperCase().codeUnitAt(0);
      if (c >= 0x40 && c < 0x60) out = String.fromCharCode(c & 0x1f);
      if (s == ' ') out = '\x00';
    }
    if (_alt) out = '\x1b$out';
    if (_ctrl || _alt) setState(() => _ctrl = _alt = false);
    _link?.keys(text: out);
  }

  void _key(TerminalKey k) {
    HapticFeedback.selectionClick();
    _term.keyInput(k, ctrl: _ctrl, alt: _alt);
    if (_ctrl || _alt) setState(() => _ctrl = _alt = false);
  }

  void _put(String s) {
    HapticFeedback.selectionClick();
    _typed(s);
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text case final t? when t.isNotEmpty) _term.paste(t);
  }

  Future<void> _copy() async {
    final s = _select.selection;
    if (s == null) return;
    final text = _term.buffer.getText(s);
    _select.clearSelection();
    await copy(context, text);
  }

  Future<void> _history() async {
    final text = await attempt(
      context,
      () => widget.session.desktop.terminalHistory(id: widget.row.id),
    );
    if (text == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _History(name: _name, text: text),
      ),
    );
  }

  TerminalTheme _theme(Tones t) {
    final p = t.palette;
    return TerminalTheme(
      cursor: t.cursor,
      selection: t.accent.withValues(alpha: 0.35),
      foreground: t.text,
      background: t.back,
      black: p[0],
      red: p[1],
      green: p[2],
      yellow: p[3],
      blue: p[4],
      magenta: p[5],
      cyan: p[6],
      white: p[7],
      brightBlack: p[8],
      brightRed: p[9],
      brightGreen: p[10],
      brightYellow: p[11],
      brightBlue: p[12],
      brightMagenta: p[13],
      brightCyan: p[14],
      brightWhite: p[15],
      searchHitBackground: p[3],
      searchHitBackgroundCurrent: p[11],
      searchHitForeground: t.back,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones, store = Scope.of(context).store;
    return Scaffold(
      appBar: TopBar(
        title: _name,
        subtitle: _offline
            ? 'Not connected'
            : widget.row.sshHost ?? shortPath(widget.row.cwd),
        actions: [
          IconBtn(LucideIcons.scrollText, label: 'History', onTap: _history),
          IconBtn(
            LucideIcons.ellipsis,
            label: 'More',
            onTap: () => terminalActions(
              context,
              widget.session,
              widget.row,
              onClosed: () {
                if (mounted) Navigator.pop(context);
              },
              onRenamed: (n) {
                if (mounted) setState(() => _name = n);
              },
            ),
          ),
        ],
      ),
      body: _closed
          ? const Blank(
              icon: LucideIcons.squareTerminal,
              title: 'This terminal was closed',
            )
          : SafeArea(
              top: false,
              child: Column(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Listener(
                            onPointerDown: (_) => _fingers++,
                            onPointerUp: (_) => _fingers--,
                            onPointerCancel: (_) => _fingers--,
                            child: GestureDetector(
                              onScaleStart: (_) => _pinch = store.terminalSize,
                              onScaleUpdate: (d) {
                                if (_fingers > 1 && _pinch != null) {
                                  store.setTerminalSize(_pinch! * d.scale);
                                }
                              },
                              child: ListenableBuilder(
                                listenable: store,
                                builder: (context, _) => TerminalView(
                                  _term,
                                  controller: _select,
                                  focusNode: _focus,
                                  autofocus: true,
                                  theme: _theme(t),
                                  deleteDetection: true,
                                  keyboardType: TextInputType.visiblePassword,
                                  keyboardAppearance: t.dark
                                      ? Brightness.dark
                                      : Brightness.light,
                                  padding: const EdgeInsets.fromLTRB(
                                    10,
                                    6,
                                    10,
                                    4,
                                  ),
                                  textStyle: TerminalStyle(
                                    fontFamily: 'GeistMono',
                                    fontSize: store.terminalSize,
                                    height: 1.25,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (!_shown) const Center(child: Pulse(size: 24)),
                        if (_select.selection != null)
                          Positioned(
                            right: 14,
                            bottom: 12,
                            child: FilledButton.icon(
                              icon: const Icon(LucideIcons.copy, size: 16),
                              label: const Text('Copy'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(64, 42),
                              ),
                              onPressed: _copy,
                            ),
                          ),
                      ],
                    ),
                  ),
                  _keys(t),
                ],
              ),
            ),
    );
  }

  Widget _keys(Tones t) {
    Widget key(
      Object label,
      VoidCallback f, {
      bool on = false,
      String? says,
      bool again = false,
    }) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: _Key(label: label, says: says, on: on, again: again, onTap: f),
    );
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: t.side,
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
              children: [
                key('esc', () => _key(TerminalKey.escape)),
                key('tab', () => _key(TerminalKey.tab)),
                key('ctrl', () => setState(() => _ctrl = !_ctrl), on: _ctrl),
                key('^C', () => _put('\x03'), says: 'Control C'),
                for (final (icon, k, says) in const [
                  (LucideIcons.arrowUp, TerminalKey.arrowUp, 'Up'),
                  (LucideIcons.arrowDown, TerminalKey.arrowDown, 'Down'),
                  (LucideIcons.arrowLeft, TerminalKey.arrowLeft, 'Left'),
                  (LucideIcons.arrowRight, TerminalKey.arrowRight, 'Right'),
                ])
                  key(icon, () => _key(k), says: says, again: true),
                key('alt', () => setState(() => _alt = !_alt), on: _alt),
                for (final s in const ['/', '-', '|', '~', '_', '*', r'$', '&'])
                  key(s, () => _put(s)),
                key('home', () => _key(TerminalKey.home)),
                key('end', () => _key(TerminalKey.end)),
                key('pgup', () => _key(TerminalKey.pageUp)),
                key('pgdn', () => _key(TerminalKey.pageDown)),
                key('^D', () => _put('\x04'), says: 'Control D'),
                key('^Z', () => _put('\x1a'), says: 'Control Z'),
                key('^R', () => _put('\x12'), says: 'Control R'),
              ],
            ),
          ),
          Container(width: 1, height: 26, color: t.line),
          IconBtn(
            LucideIcons.clipboardPaste,
            label: 'Paste',
            size: 18,
            onTap: _paste,
          ),
          IconBtn(
            LucideIcons.keyboard,
            label: 'Keyboard',
            size: 19,
            onTap: () =>
                _focus.hasFocus ? _focus.unfocus() : _focus.requestFocus(),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _Key extends StatefulWidget {
  const _Key({
    required this.label,
    required this.onTap,
    required this.on,
    required this.again,
    this.says,
  });
  final Object label;
  final String? says;
  final VoidCallback onTap;
  final bool on;

  /// Goes on while it is held.
  final bool again;
  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  Timer? _timer;
  bool _down = false;
  void _end() {
    _timer?.cancel();
    if (mounted && _down) setState(() => _down = false);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones, l = widget.label;
    final ink = widget.on ? t.onAccent : t.text;
    return Semantics(
      button: true,
      label: widget.says ?? (l is String ? l : null),
      child: GestureDetector(
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => _end(),
        onTapCancel: () {
          if (_timer?.isActive != true) _end();
        },
        onLongPressStart: !widget.again
            ? null
            : (_) => _timer = Timer.periodic(
                const Duration(milliseconds: 70),
                (_) => widget.onTap(),
              ),
        onLongPressEnd: (_) => _end(),
        onLongPressCancel: _end,
        child: Container(
          constraints: const BoxConstraints(minWidth: 42),
          padding: const EdgeInsets.symmetric(horizontal: 11),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: widget.on
                ? t.accent
                : _down
                ? t.active
                : t.hover,
            shape: squircle(13),
          ),
          child: l is IconData
              ? Icon(l, size: 17, color: ink)
              : Text(
                  l as String,
                  style: mono.copyWith(fontSize: 13, height: 1, color: ink),
                ),
        ),
      ),
    );
  }
}

/// All it printed, to read and to copy.
class _History extends StatefulWidget {
  const _History({required this.name, required this.text});
  final String name, text;
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  static final _codes = RegExp(
    r'\x1b\[[0-?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(\x07|\x1b\\)|\x1b[@-_]|\r|[\x00-\x08\x0b-\x1f]',
  );
  late final _plain = widget.text.replaceAll(_codes, '').trimRight();
  late final _lines = _plain.split('\n');
  String _find = '';
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    final l = _find.isEmpty
        ? _lines
        : _lines.where((l) => l.toLowerCase().contains(_find)).toList();
    return Scaffold(
      appBar: TopBar(
        middle: TextField(
          autocorrect: false,
          style: const TextStyle(fontSize: 16.5),
          onChanged: (s) => setState(() => _find = s.toLowerCase()),
          decoration: InputDecoration(
            hintText: 'Search ${widget.name}',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        actions: [
          IconBtn(
            LucideIcons.copy,
            label: 'Copy all',
            size: 18,
            onTap: () => copy(context, _plain),
          ),
        ],
      ),
      body: SelectionArea(
        child: ListView.builder(
          reverse: true,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 30),
          itemCount: l.length,
          itemBuilder: (_, i) => Text(
            l[l.length - 1 - i],
            style: mono.copyWith(fontSize: 12, color: t.text),
          ),
        ),
      ),
    );
  }
}
