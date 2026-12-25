import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../session.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';
import '../widgets/code.dart';
import '../widgets/common.dart';
import '../widgets/markdown.dart';

const _pictures = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'ico'};

/// A file a message names, or one that was looked up: text, or a picture.
Future<void> openFile(
  BuildContext context,
  Session s,
  String thread,
  String path, {
  void Function(String path)? onMention,
}) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    builder: (_) => _pictures.contains(languageOf(path))
        ? PictureScreen(session: s, thread: thread, path: path)
        : FileScreen(
            session: s,
            thread: thread,
            path: path,
            onMention: onMention,
          ),
  ),
);

Future<void> share(BuildContext context, String text) async {
  final box = context.findRenderObject() as RenderBox?;
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        // An iPad wants to know where the sheet comes from.
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  } catch (e) {
    if (context.mounted) await copy(context, text);
  }
}

class FileScreen extends StatefulWidget {
  const FileScreen({
    super.key,
    required this.session,
    required this.thread,
    required this.path,
    this.onMention,
    this.load,
    this.actions = const [],
  });
  final Session session;
  final String thread, path;

  /// Where it comes from, when it isn't a file of the thread's folder.
  final Future<FileView> Function()? load;
  final List<(IconData, String, VoidCallback)> actions;
  final void Function(String path)? onMention;
  @override
  State<FileScreen> createState() => _FileScreenState();
}

class _FileScreenState extends State<FileScreen> {
  late Future<FileView> _file = _load();
  final _scroll = ScrollController();
  bool _wrap = false, _source = false;
  List<TextSpan>? _lines;
  Tones? _for;

  Future<FileView> _load() =>
      widget.load?.call() ??
      widget.session.desktop.file(thread: widget.thread, name: widget.path);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  static const _height = 20.0;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _file,
    builder: (context, l) {
      final t = context.tones, f = l.data;
      final md = languageOf(widget.path) == 'md' && !_source;
      final text = f?.state == FileState.text ? f!.text : null;
      return Scaffold(
        extendBodyBehindAppBar: true,
        appBar: TopBar(
          title: folderName(widget.path),
          subtitle: f?.path ?? widget.path,
          actions: [
            if (text != null) ...[
              if (languageOf(widget.path) == 'md')
                IconBtn(
                  md ? LucideIcons.code : LucideIcons.bookOpen,
                  label: md ? 'Source' : 'Read',
                  onTap: () => setState(() => _source = !_source),
                )
              else
                IconBtn(
                  LucideIcons.textWrap,
                  label: 'Wrap lines',
                  color: _wrap ? t.accent : null,
                  onTap: () => setState(() => _wrap = !_wrap),
                ),
              Builder(
                builder: (context) => IconBtn(
                  LucideIcons.ellipsis,
                  label: 'More',
                  onTap: () => showActions(context, folderName(widget.path), [
                    if (widget.onMention != null)
                      (
                        LucideIcons.atSign,
                        'Mention in the message',
                        () {
                          widget.onMention!(widget.path);
                          Navigator.pop(context);
                        },
                      ),
                    (LucideIcons.copy, 'Copy text', () => copy(context, text)),
                    (
                      LucideIcons.link,
                      'Copy path',
                      () => copy(context, f!.path),
                    ),
                    (LucideIcons.share, 'Share', () => share(context, text)),
                    ...widget.actions,
                  ]),
                ),
              ),
            ],
          ],
        ),
        body: Builder(
          builder: (context) => l.hasError
              ? Blank(
                  icon: LucideIcons.wifiOff,
                  title: told(l.error!),
                  action: OutlinedButton(
                    onPressed: () => setState(() => _file = _load()),
                    child: const Text('Try again'),
                  ),
                )
              : f == null
              ? const Center(child: Pulse(size: 24))
              : switch (f.state) {
                  FileState.folder => const Blank(
                    icon: LucideIcons.folder,
                    title: 'This is a folder',
                  ),
                  FileState.missing => const Blank(
                    icon: LucideIcons.fileX,
                    title: 'There is no such file any more',
                  ),
                  FileState.unreadable => Blank(
                    icon: LucideIcons.fileX,
                    title: 'It can’t be shown',
                    text: f.text,
                  ),
                  FileState.text =>
                    md
                        ? SingleChildScrollView(
                            padding: MediaQuery.paddingOf(context)
                                .add(const EdgeInsets.fromLTRB(20, 16, 20, 40)),
                            child: SelectionArea(child: Markdown(f.text)),
                          )
                        : _code(context, t, f),
                },
        ),
      );
    },
  );

  Widget _code(BuildContext context, Tones t, FileView f) {
    if (_lines == null || !identical(_for, t)) {
      _for = t;
      _lines = _split(
        colored(
          t,
          f.text,
          languageOf(widget.path),
          mono.copyWith(color: t.text),
        ),
      );
    }
    final l = _lines!, pad = MediaQuery.paddingOf(context);
    if (f.line > 4 && !_scroll.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients && !_wrap) {
          _scroll.jumpTo(
            ((f.line - 4) * _height).clamp(0, _scroll.position.maxScrollExtent),
          );
        }
      });
    }
    final digits = '${l.length}'.length * 8.0 + 20;
    Widget line(int i) => ColoredBox(
      color: i + 1 == f.line ? t.active : Colors.transparent,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: digits,
            child: Text(
              '${i + 1}',
              textAlign: TextAlign.right,
              style: mono.copyWith(
                fontSize: 11.5,
                height: _height / 11.5,
                color: t.dim,
              ),
            ),
          ),
          const SizedBox(width: 14),
          if (_wrap)
            Expanded(child: Text.rich(l[i]))
          else
            Text.rich(l[i], softWrap: false),
          const SizedBox(width: 16),
        ],
      ),
    );
    final note = f.truncated
        ? Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              'The rest is on the desktop: the file is long',
              style: TextStyle(color: t.dim),
            ),
          )
        : null;
    if (_wrap) {
      return SelectionArea(
        child: ListView.builder(
          controller: _scroll,
          padding: pad.add(const EdgeInsets.symmetric(vertical: 10)),
          itemCount: l.length + (note == null ? 0 : 1),
          itemBuilder: (_, i) => i == l.length ? note! : line(i),
        ),
      );
    }
    final longest = f.text
        .split('\n')
        .fold(0, (n, s) => s.length > n ? s.length : n);
    final width = (longest * 7.6 + digits + 40).clamp(
      MediaQuery.sizeOf(context).width,
      12000.0,
    );
    return SelectionArea(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: width,
          child: ListView.builder(
            controller: _scroll,
            padding: pad.add(const EdgeInsets.symmetric(vertical: 10)),
            itemExtent: note == null ? _height : null,
            itemCount: l.length + (note == null ? 0 : 1),
            itemBuilder: (_, i) => i == l.length ? note! : line(i),
          ),
        ),
      ),
    );
  }
}

/// Coloured text, line by line.
List<TextSpan> _split(TextSpan all) {
  final lines = <List<InlineSpan>>[[]];
  void walk(InlineSpan s, TextStyle? style) {
    if (s is! TextSpan) return;
    final st = style?.merge(s.style) ?? s.style;
    if (s.text case final text?) {
      for (final (i, part) in text.split('\n').indexed) {
        if (i > 0) lines.add([]);
        if (part.isNotEmpty) lines.last.add(TextSpan(text: part, style: st));
      }
    }
    for (final c in s.children ?? const <InlineSpan>[]) {
      walk(c, st);
    }
  }

  walk(all, null);
  final base = (all.style ?? mono).copyWith(
    height: _FileScreenState._height / 12.5,
  );
  return [for (final l in lines) TextSpan(style: base, children: l)];
}

/// A picture of the desktop's, as it is in a message.
class DesktopPicture extends StatefulWidget {
  const DesktopPicture({
    super.key,
    required this.session,
    required this.thread,
    required this.path,
    this.height = 200,
  });
  final Session session;
  final String thread, path;
  final double height;
  @override
  State<DesktopPicture> createState() => _DesktopPictureState();
}

class _DesktopPictureState extends State<DesktopPicture>
    with AutomaticKeepAliveClientMixin {
  late final Future<Uint8List?> _bytes = widget.session.desktop
      .image(thread: widget.thread, name: widget.path)
      .catchError((Object _) => null);
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = context.tones;
    return FutureBuilder(
      future: _bytes,
      builder: (context, b) {
        Widget none(IconData icon) => Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: ShapeDecoration(color: t.surface, shape: squircle(16)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: t.dim),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  folderName(widget.path),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: t.muted),
                ),
              ),
            ],
          ),
        );
        if (b.connectionState != ConnectionState.done) {
          return Container(
            width: widget.height,
            height: widget.height,
            alignment: Alignment.center,
            decoration: ShapeDecoration(color: t.surface, shape: squircle(18)),
            child: const Pulse(size: 18),
          );
        }
        if (b.data == null) return none(LucideIcons.imageOff);
        return Tap(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) =>
                  PictureScreen(title: folderName(widget.path), bytes: b.data),
            ),
          ),
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(18),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: widget.height),
              child: Image.memory(
                b.data!,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => none(LucideIcons.imageOff),
              ),
            ),
          ),
        );
      },
    );
  }
}

class PictureScreen extends StatelessWidget {
  const PictureScreen({
    super.key,
    this.session,
    this.thread,
    this.path,
    this.title,
    this.bytes,
  });
  final Session? session;
  final String? thread, path, title;
  final Uint8List? bytes;
  @override
  Widget build(BuildContext context) => Scaffold(
    extendBodyBehindAppBar: true,
    backgroundColor: Colors.black,
    appBar: TopBar(title: title ?? folderName(path ?? '')),
    body: FutureBuilder(
      future: bytes != null
          ? Future.value(bytes)
          : session!.desktop.image(thread: thread!, name: path!),
      builder: (_, b) => b.connectionState != ConnectionState.done
          ? const Center(child: Pulse(size: 24))
          : b.data == null
          ? Blank(
              icon: LucideIcons.imageOff,
              title: 'The picture can’t be shown',
              text: b.hasError ? told(b.error!) : '',
            )
          : InteractiveViewer(
              maxScale: 8,
              child: Center(child: Image.memory(b.data!)),
            ),
    ),
  );
}

/// Finds a file of the thread's folder by a part of its name.
class FindFileScreen extends StatefulWidget {
  const FindFileScreen({
    super.key,
    required this.session,
    required this.thread,
    this.onMention,
  });
  final Session session;
  final String thread;
  final void Function(String path)? onMention;
  @override
  State<FindFileScreen> createState() => _FindFileScreenState();
}

class _FindFileScreenState extends State<FindFileScreen> {
  final _text = TextEditingController();
  Timer? _wait;
  List<Hint>? _found;
  String? _error;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    final n = ++_asked;
    try {
      final l = await widget.session.desktop.hints(
        thread: widget.thread,
        kind: HintKind.file,
        query: _text.text.trim(),
      );
      if (mounted && n == _asked) {
        setState(() {
          _found = l;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted && n == _asked) setState(() => _error = told(e));
    }
  }

  void _type(String text) {
    _text
      ..text = text
      ..selection = TextSelection.collapsed(offset: text.length);
    _look();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones, l = _found;
    return Scaffold(
      appBar: TopBar(
        middle: TextField(
          controller: _text,
          autofocus: true,
          autocorrect: false,
          style: const TextStyle(fontSize: 16.5),
          decoration: const InputDecoration(
            hintText: 'Find a file or folder',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
          onChanged: (_) {
            _wait?.cancel();
            _wait = Timer(const Duration(milliseconds: 140), _look);
          },
        ),
        actions: [
          if (_text.text.isNotEmpty)
            IconBtn(LucideIcons.x, label: 'Clear', onTap: () => _type('')),
        ],
      ),
      body: _error != null
          ? Blank(icon: LucideIcons.wifiOff, title: _error!)
          : l == null
          ? const Center(child: Pulse(size: 24))
          : l.isEmpty
          ? const Blank(
              icon: LucideIcons.fileSearch,
              title: 'No file like that',
            )
          : ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 6),
              itemCount: l.length,
              itemBuilder: (_, i) => Tap(
                scale: 0.99,
                onTap: () => l[i].folder
                    ? _type(
                        l[i].name.endsWith('/') ? l[i].name : '${l[i].name}/',
                      )
                    : openFile(
                        context,
                        widget.session,
                        widget.thread,
                        l[i].name,
                        onMention: widget.onMention,
                      ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        l[i].folder ? LucideIcons.folder : LucideIcons.file,
                        size: 18,
                        color: l[i].folder ? t.accent : t.dim,
                      ),
                      const SizedBox(width: 14),
                      Expanded(child: PathName(l[i].name)),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class PathName extends StatelessWidget {
  const PathName(this.path, {super.key});
  final String path;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, name = folderName(path);
    final dir = path.length > name.length
        ? path.substring(0, path.lastIndexOf(name))
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500),
        ),
        if (dir.isNotEmpty)
          Text(
            dir,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: t.dim),
          ),
      ],
    );
  }
}
