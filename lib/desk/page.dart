import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../screens/preview.dart' show openPreview;
import 'far.dart';
import 'kit.dart';
import 'live.dart';

/// The state of a page in the desktop's browser.
Json? pageIn(Json tree, String id) {
  Json? found;
  void look(Json w) {
    for (final g in rows(w['groups'])) {
      for (final t in rows(g['tabs'])) {
        if (t['id'] == id) found = t;
      }
    }
  }

  rows(tree['pinned']).forEach(look);
  for (final e in rows(tree['list'])) {
    if (e['workspace'] is Json) look(e['workspace'] as Json);
    rows(e['workspaces']).forEach(look);
  }
  return found;
}

/// A tab of the desktop's browser. It runs there, with what one is signed in to there; the phone sees and touches it.
class PageScreen extends StatefulWidget {
  const PageScreen({
    super.key,
    required this.session,
    required this.id,
    required this.ws,
  });
  final Session session;
  final String id, ws;
  @override
  State<PageScreen> createState() => _PageScreenState();
}

class _PageScreenState extends State<PageScreen> {
  late final _feed = Feed(session)..addListener(_news);
  final _lens = Lens(high: true), _focus = FocusNode();
  final _url = TextEditingController(), _find = TextEditingController();
  final _bar = FocusNode();
  Json _page = const {};
  Timer? _timer;

  /// What it said last, and one has seen.
  String _read = '';
  bool _finding = false, _touched = false, _asking = false, _picks = false;

  Session get session => widget.session;

  @override
  void initState() {
    super.initState();
    _bar.addListener(() => setState(() {}));
    _focus.addListener(() => setState(() {}));
    _show();
  }

  Future<void> _show() async {
    await attempt(context, () => session.far.ask('go', [widget.ws, widget.id]));
    await _look();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _look());
  }

  Future<void> _look() async {
    try {
      final v = pageIn(await session.far.ask('tree') as Json, widget.id);
      if (!mounted) return;
      if (v == null) {
        say(context, 'This tab was closed');
        return Navigator.pop(context);
      }
      setState(() => _page = v['web'] is Json ? v['web'] as Json : v);
      if (!_bar.hasFocus) _url.text = '${_page['url'] ?? ''}';
    } catch (_) {
      // The picture says that it is gone.
    }
  }

  Future<void> _news() async {
    if (!mounted) return;
    takeCopy(context, session, _feed.about);
    if (_touched && _feed.about['types'] == true && !_focus.hasFocus) {
      _touched = false;
      _focus.requestFocus();
    }
    if (_feed.about['wish'] is Json && !_asking) {
      _asking = true;
      await grant(context, session, _feed.about['wish'] as Json);
      _asking = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _feed
      ..removeListener(_news)
      ..dispose();
    _lens.dispose();
    for (final f in [_focus, _bar]) {
      f.dispose();
    }
    _url.dispose();
    _find.dispose();
    super.dispose();
  }

  Future<void> _do(String what, [Object? value]) async {
    await attempt(
      context,
      () => session.far.ask('page', [widget.id, what, value]),
    );
    Timer(const Duration(milliseconds: 250), _look);
  }

  Rect? _place() {
    final p = _feed.pane(widget.id);
    return rect(p?['page']) ?? rect(p?['at']);
  }

  void _more() {
    final muted = _page['mute'] == true;
    showActions(context, '${_page['title'] ?? 'Page'}', [
      (
        LucideIcons.search,
        'Find in page',
        () => setState(() => _finding = true),
      ),
      (
        LucideIcons.sparkles,
        'Ask the browser to do something',
        () async {
          final q = await askText(
            context,
            title: 'Ask the browser',
            hint: 'Open the newest invoice and tell me its total',
            note: 'An agent on the desktop works with this page.',
            action: 'Ask',
            lines: 3,
          );
          if (q != null) await _do('ask', q);
        },
      ),
      (
        LucideIcons.squareMousePointer,
        'Point at something for a chat',
        () async {
          await _do('pick');
          if (mounted) setState(() => _picks = true);
        },
      ),
      (LucideIcons.zoomIn, 'Larger', () => _do('zoom', 1)),
      (LucideIcons.zoomOut, 'Smaller', () => _do('zoom', -1)),
      if (_page['zoom'] != 0)
        (LucideIcons.scan, 'Its own size', () => _do('zoom', 0)),
      (
        muted ? LucideIcons.volume2 : LucideIcons.volumeX,
        muted ? 'Sound on' : 'Mute',
        () => _do('mute'),
      ),
      (LucideIcons.code, 'Developer tools on the desktop', () => _do('tools')),
      (
        LucideIcons.copy,
        'Copy address',
        () => copy(context, '${_page['url']}'),
      ),
      (
        LucideIcons.smartphone,
        'Open in the phone’s browser',
        () => openPreview(context, session, '${_page['url']}'),
      ),
      (
        LucideIcons.monitor,
        'Whole window',
        () => push(context, LiveScreen(session: session)),
      ),
      (
        LucideIcons.ellipsis,
        'All of the desktop’s menu',
        () => farMenu(
          context,
          session,
          'tab',
          widget.id,
          title: '${_page['title'] ?? 'Page'}',
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones, busy = _page['loading'] == true;
    final low = MediaQuery.viewPaddingOf(context).bottom;
    final ask = _page['ask'];
    return Scaffold(
      backgroundColor: t.back,
      appBar: TopBar(
        middle: Container(
          height: 44,
          padding: const EdgeInsets.only(left: 14, right: 4),
          decoration: raised(t, 18),
          child: Row(
            children: [
              if (!_bar.hasFocus) ...[
                Icon(
                  '${_page['url']}'.startsWith('https')
                      ? LucideIcons.lock
                      : LucideIcons.globe,
                  size: 15,
                  color: t.dim,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: TextField(
                  controller: _url,
                  focusNode: _bar,
                  autocorrect: false,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.go,
                  onTap: () => _url.selection = TextSelection(
                    baseOffset: 0,
                    extentOffset: _url.text.length,
                  ),
                  onSubmitted: (v) => _do('go', v.trim()),
                  style: const TextStyle(fontSize: 14.5),
                  decoration: const InputDecoration(
                    hintText: 'Search or type an address',
                    filled: false,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
              IconBtn(
                busy ? LucideIcons.x : LucideIcons.rotateCw,
                label: 'Reload',
                box: 38,
                size: 17,
                onTap: () => _do('reload'),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          SizedBox(
            height: 2,
            child: busy
                ? LinearProgressIndicator(
                    color: t.accent,
                    backgroundColor: Colors.transparent,
                  )
                : null,
          ),
          if (_finding)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _find,
                      autofocus: true,
                      onChanged: (v) => _do('find', v),
                      onSubmitted: (v) => _do('next', v),
                      decoration: const InputDecoration(
                        hintText: 'Find in page',
                      ),
                    ),
                  ),
                  if (_page['found'] is List)
                    Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Text(
                        (_page['found'] as List).join('/'),
                        style: TextStyle(color: t.dim),
                      ),
                    ),
                  IconBtn(
                    LucideIcons.chevronUp,
                    label: 'Previous',
                    onTap: () => _do('previous', _find.text),
                  ),
                  IconBtn(
                    LucideIcons.chevronDown,
                    label: 'Next',
                    onTap: () => _do('next', _find.text),
                  ),
                  IconBtn(
                    LucideIcons.x,
                    label: 'Close',
                    onTap: () {
                      _find.clear();
                      _do('find', null);
                      setState(() => _finding = false);
                    },
                  ),
                ],
              ),
            ),
          if (_picks)
            _Note(
              icon: LucideIcons.squareMousePointer,
              text: 'Tap what the chat should know about',
              onClose: () {
                _do('pick');
                setState(() => _picks = false);
              },
            ),
          if (ask is Json && (ask['busy'] == true || '${ask['says']}' != _read))
            if ('${ask['says']}'.isNotEmpty || ask['busy'] == true)
              _Note(
                icon: LucideIcons.sparkles,
                text: '${ask['says']}'.isEmpty
                    ? 'The browser is at work…'
                    : '${ask['says']}',
                onClose: ask['busy'] == true
                    ? null
                    : () => setState(() => _read = '${ask['says']}'),
              ),
          Expanded(
            child: Pane(
              feed: _feed,
              lens: _lens,
              only: _place,
              onTouch: () {
                _touched = true;
                // Its own answer comes a little later than the picture.
                Timer(const Duration(milliseconds: 500), _news);
              },
            ),
          ),
          Keys(feed: _feed, focus: _focus, bar: _focus.hasFocus),
          if (!_focus.hasFocus)
            Container(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 4 + low),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: t.line)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconBtn(
                    LucideIcons.chevronLeft,
                    label: 'Page back',
                    size: 24,
                    color: _page['back'] == true ? t.text : t.dim,
                    onTap: _page['back'] == true ? () => _do('back') : null,
                  ),
                  IconBtn(
                    LucideIcons.chevronRight,
                    label: 'Page forward',
                    size: 24,
                    color: _page['forward'] == true ? t.text : t.dim,
                    onTap: _page['forward'] == true
                        ? () => _do('forward')
                        : null,
                  ),
                  Turn(color: t.text),
                  IconBtn(
                    LucideIcons.keyboard,
                    label: 'Keyboard',
                    color: t.text,
                    onTap: _focus.requestFocus,
                  ),
                  IconBtn(
                    LucideIcons.ellipsis,
                    label: 'More',
                    color: t.text,
                    onTap: _more,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text, this.onClose});
  final IconData icon;
  final String text;
  final VoidCallback? onClose;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: ShapeDecoration(
        color: t.accent.withValues(alpha: 0.14),
        shape: squircle(18),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: t.accent),
          const SizedBox(width: 12),
          Expanded(child: Text(text, maxLines: 3)),
          if (onClose != null)
            IconBtn(LucideIcons.x, label: 'Stop', box: 34, onTap: onClose),
        ],
      ),
    );
  }
}
