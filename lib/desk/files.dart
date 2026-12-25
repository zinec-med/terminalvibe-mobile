import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../screens/files.dart' show FileScreen;
import '../screens/terminals.dart' show terminalAt;
import '../app.dart';
import '../src/rust/api/types.dart' show FileView, FileState;
import '../widgets/code.dart' show languageOf;
import 'far.dart';
import 'kit.dart';

/// What is asked for when a file or folder is to be chosen.
typedef Choose = ({bool folder, bool many, List<String> kinds});

const _pictures = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'ico'};
const _foreign = {
  'pdf': LucideIcons.fileText,
  'doc': LucideIcons.fileText,
  'docx': LucideIcons.fileText,
  'xls': LucideIcons.fileSpreadsheet,
  'xlsx': LucideIcons.fileSpreadsheet,
  'ppt': LucideIcons.presentation,
  'pptx': LucideIcons.presentation,
  'zip': LucideIcons.fileArchive,
  'gz': LucideIcons.fileArchive,
  'tar': LucideIcons.fileArchive,
  '7z': LucideIcons.fileArchive,
  'mp4': LucideIcons.fileVideoCamera,
  'mov': LucideIcons.fileVideoCamera,
  'webm': LucideIcons.fileVideoCamera,
  'mp3': LucideIcons.fileMusic,
  'wav': LucideIcons.fileMusic,
  'apk': LucideIcons.package,
  'dmg': LucideIcons.package,
  'exe': LucideIcons.package,
};

IconData fileSign(String name) {
  final e = languageOf(name);
  return _pictures.contains(e)
      ? LucideIcons.fileImage
      : _foreign[e] ??
            (e == 'md' || e == 'txt'
                ? LucideIcons.fileText
                : LucideIcons.fileCode);
}

/// The desktop's files: look, make, rename, throw away, and bring here. Or choose one.
class FolderScreen extends StatefulWidget {
  const FolderScreen({
    super.key,
    required this.session,
    this.path,
    this.choose,
    this.title,
  });
  final Session session;

  /// The active workspace's folder without one.
  final String? path;
  final Choose? choose;
  final String? title;
  @override
  State<FolderScreen> createState() => _FolderScreenState();
}

class _FolderScreenState extends State<FolderScreen> {
  /// Where it began: from there, back leaves.
  String? _at, _root;
  List<Json>? _files;
  Object? _error;
  Map<String, String> _git = const {};
  bool _all = false;
  final _picked = <String>{};

  Reach get _far => widget.session.far;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    var at = widget.path;
    if (at == null || at.isEmpty) {
      try {
        at = await folderOf(widget.session);
      } catch (_) {}
    }
    await _go(at == null || at.isEmpty ? '~' : at);
  }

  Future<void> _go(String path) async {
    try {
      final l = await _far.run('fs:list-dir', [path]);
      if (!mounted) return;
      if (l == null) {
        if (_at == null && path != '~') return await _go('~');
        return say(context, 'That folder can’t be opened');
      }
      setState(() {
        _files = rows(l);
        // `~` is somewhere: its files say where.
        _at = path != '~'
            ? path
            : _files!.isEmpty
            ? path
            : up('${_files!.first['path']}') ?? path;
        _error = null;
        _root ??= _at;
      });
    } catch (e) {
      if (!mounted) return;
      return setState(() => _error = e);
    }
    try {
      final g = await _far.run('git:status', [_at]);
      if (mounted) {
        setState(
          () => _git = {
            if (g is Json)
              for (final e in g.entries) e.key: '${e.value}',
          },
        );
      }
    } catch (_) {
      // Without the marks, then.
    }
  }

  Future<void> _again() => _go(_at ?? '~');

  Future<void> _new(bool dir) async {
    final n = await askText(
      context,
      title: dir ? 'New folder' : 'New file',
      hint: dir ? 'Name' : 'notes.md',
      action: 'Create',
    );
    if (n == null || !mounted) return;
    final r = await attempt(
      context,
      () => _far.run('fs:create', [_at, n, dir]),
    );
    if (r == false && mounted) say(context, 'That name is taken or not valid');
    await _again();
  }

  Future<void> _put() async {
    final l = await attempt(context, () => upload(widget.session, many: true));
    if (l == null || l.isEmpty || !mounted) return;
    say(context, 'Copied to ${up(l.first) ?? 'the desktop'}');
    await _go(up(l.first) ?? _at!);
  }

  void _more(Json f) {
    final path = '${f['path']}', name = '${f['name']}', dir = f['dir'] == true;
    showActions(
      context,
      name,
      [
        if (!dir)
          (
            LucideIcons.download,
            'Open on this phone',
            () => bring(context, widget.session, path),
          ),
        if (dir) ...[
          (
            LucideIcons.messageCirclePlus,
            'New thread here',
            () {
              final app = Scope.of(context);
              Navigator.popUntil(context, (r) => r.isFirst);
              app.openNew(path);
            },
          ),
          (
            LucideIcons.squareTerminal,
            'New terminal here',
            () => terminalAt(context, widget.session, path),
          ),
        ],
        (LucideIcons.copy, 'Copy path', () => copy(context, path)),
        (
          LucideIcons.monitor,
          'Show in the desktop’s file manager',
          () =>
              attempt(context, () => _far.run('shell:show-in-folder', [path])),
        ),
        (
          LucideIcons.code,
          'Open in VS Code there',
          () =>
              attempt(context, () => _far.run('shell:open-in-vscode', [path])),
        ),
        if (!dir)
          (
            LucideIcons.squareArrowOutUpRight,
            'Open in its program there',
            () =>
                attempt(context, () => _far.run('shell:open-document', [path])),
          ),
        (
          LucideIcons.pencilLine,
          'Rename',
          () async {
            final n = await askText(context, title: 'Rename', value: name);
            if (n == null || n == name || !mounted) return;
            final ok = await attempt(
              context,
              () => _far.run('fs:rename', [path, n]),
            );
            if (ok == false && mounted) {
              say(context, 'That name is taken or not valid');
            }
            await _again();
          },
        ),
        (
          LucideIcons.trash2,
          'Move to the trash',
          () async {
            if (!await confirm(
                  context,
                  title: 'Move to the trash?',
                  text: '“$name” goes to the desktop’s trash.',
                  action: 'Move to trash',
                  danger: true,
                ) ||
                !mounted) {
              return;
            }
            await attempt(context, () => _far.run('fs:trash', [path]));
            await _again();
          },
        ),
      ],
      danger: const {'Move to the trash'},
    );
  }

  bool _fits(Json f) {
    final c = widget.choose;
    if (c == null || f['dir'] == true) return true;
    return !c.folder &&
        (c.kinds.isEmpty || c.kinds.contains(languageOf('${f['name']}')));
  }

  void _tap(Json f) {
    final path = '${f['path']}', c = widget.choose;
    if (f['dir'] == true) {
      _go(path);
    } else if (c == null) {
      openHostFile(context, widget.session, path);
    } else if (c.many) {
      setState(
        () => _picked.contains(path) ? _picked.remove(path) : _picked.add(path),
      );
    } else {
      Navigator.pop(context, [path]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones, at = _at, c = widget.choose;
    final all = _files ?? const [];
    final hidden = all.where((f) => '${f['name']}'.startsWith('.')).length;
    final l = [
      for (final f in all)
        if ((_all || !'${f['name']}'.startsWith('.')) && _fits(f)) f,
    ];
    final above = at == null ? null : up(at);
    return PopScope(
      canPop: !(_root != null && at != _root && at!.startsWith(_root!)),
      onPopInvokedWithResult: (gone, _) {
        if (!gone && above != null) _go(above);
      },
      child: DeskPage(
        title: widget.title ?? (at == null ? 'Files' : base(at)),
        subtitle: at,
        onRefresh: _again,
        actions: [
          if (c == null || c.folder)
            IconBtn(
              LucideIcons.folderPlus,
              label: 'New folder',
              color: t.text,
              onTap: () => _new(true),
            ),
          if (c == null)
            Builder(
              builder: (context) => IconBtn(
                LucideIcons.ellipsis,
                label: 'More',
                color: t.text,
                onTap: () => showActions(context, 'Folder', [
                  (LucideIcons.filePlus, 'New file', () => _new(false)),
                  (LucideIcons.upload, 'Copy files from this phone', _put),
                  (
                    _all ? LucideIcons.eyeOff : LucideIcons.eye,
                    _all ? 'Leave out hidden files' : 'Show hidden files',
                    () => setState(() => _all = !_all),
                  ),
                  (
                    LucideIcons.squareTerminal,
                    'New terminal here',
                    () => terminalAt(context, widget.session, at ?? ''),
                  ),
                  (LucideIcons.copy, 'Copy path', () => copy(context, at!)),
                ]),
              ),
            ),
        ],
        foot: c != null && (c.folder || c.many) && at != null
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: FilledButton(
                    onPressed: c.many && _picked.isEmpty
                        ? null
                        : () => Navigator.pop(
                            context,
                            c.folder ? [at] : _picked.toList(),
                          ),
                    child: Text(
                      c.folder
                          ? 'Choose “${base(at)}”'
                          : 'Choose ${_picked.length}',
                    ),
                  ),
                ),
              )
            : null,
        children: [
          if (_files == null)
            _error == null
                ? const SizedBox(
                    height: 320,
                    child: Center(child: Pulse(size: 24)),
                  )
                : Blank(
                    icon: LucideIcons.cloudAlert,
                    title: 'That didn’t work',
                    text: told(_error!),
                    action: FilledButton(
                      onPressed: _start,
                      child: const Text('Try again'),
                    ),
                  )
          else ...[
            if (at != null) _Crumbs(path: at, onGo: _go),
            if (l.isEmpty)
              Blank(
                icon: LucideIcons.folderOpen,
                title: hidden > 0 ? 'Only hidden files' : 'Nothing in here',
              )
            else
              Group(
                children: [
                  for (final f in l)
                    () {
                      final dir = f['dir'] == true, path = '${f['path']}';
                      final mark = _git[path];
                      // A folder shows that something in it has changed.
                      final inside =
                          dir &&
                          _git.keys.any(
                            (k) =>
                                k.startsWith('$path/') ||
                                k.startsWith('$path\\'),
                          );
                      return Line(
                        icon: dir
                            ? LucideIcons.folder
                            : fileSign('${f['name']}'),
                        title: '${f['name']}',
                        check: _picked.contains(path),
                        chevron: dir,
                        trailing: mark != null
                            ? Tag(
                                mark == 'U' ? 'New' : 'Changed',
                                color: mark == 'U' ? t.good : t.warn,
                              )
                            : inside
                            ? Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: t.warn,
                                  shape: BoxShape.circle,
                                ),
                              )
                            : const SizedBox(),
                        onTap: () => _tap(f),
                        onLongPress: c == null ? () => _more(f) : null,
                      );
                    }(),
                ],
              ),
            if (!_all && hidden > 0)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Center(
                  child: Tap(
                    onTap: () => setState(() => _all = true),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        'Show $hidden hidden',
                        style: TextStyle(fontSize: 13.5, color: t.muted),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Crumbs extends StatelessWidget {
  const _Crumbs({required this.path, required this.onGo});
  final String path;
  final ValueChanged<String> onGo;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, l = <String>[];
    String? p = path;
    while (p != null) {
      l.insert(0, p);
      p = up(p);
    }
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        children: [
          for (final (i, c) in l.reversed.indexed) ...[
            if (i > 0) Icon(LucideIcons.chevronRight, size: 14, color: t.dim),
            Tap(
              onTap: () => onGo(c),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: ShapeDecoration(
                  color: i == 0 ? t.hover : Colors.transparent,
                  shape: squircle(13),
                ),
                child: Text(
                  base(c),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: i == 0 ? t.text : t.muted,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The folder a path lies in; none above `/` or `C:\`.
String? up(String path) {
  final win = path.contains('\\'), cut = win ? '\\' : '/';
  var p = path;
  while (p.length > 1 && p.endsWith(cut)) {
    p = p.substring(0, p.length - 1);
  }
  final i = p.lastIndexOf(cut);
  if (i < 0 || p == cut) return null;
  if (win) {
    return i == 2 && p.length == 3 ? null : p.substring(0, i == 2 ? 3 : i);
  }
  return i == 0 ? '/' : p.substring(0, i);
}

/// The folder of the workspace that is open on the desktop.
Future<String> folderOf(Session s) async {
  final v = await s.far.ask('tree') as Json;
  String? at;
  void look(Object? w) {
    if (w is Json && w['id'] == v['active']) at = '${w['cwd'] ?? ''}';
  }

  for (final e in [...rows(v['pinned']), ...rows(v['list'])]) {
    look(e);
    look(e['workspace']);
    for (final w in rows(e['workspaces'])) {
      look(w);
    }
  }
  return at ?? '';
}

/// Any file of the desktop's.
Future<void> openHostFile(BuildContext context, Session s, String path) async {
  final kind = languageOf(path);
  final actions = [
    (LucideIcons.download, 'Open on this phone', () => bring(context, s, path)),
  ];
  if (_pictures.contains(kind)) {
    return push(context, _Picture(session: s, path: path));
  }
  if (_foreign.containsKey(kind)) return bring(context, s, path);
  return push(
    context,
    FileScreen(
      session: s,
      thread: '',
      path: path,
      actions: actions,
      load: () async {
        final v = await s.far.run('fs:attachment-preview', [path]) as Json;
        return FileView(
          path: path,
          line: 0,
          truncated: false,
          state: v['error'] == null ? FileState.text : FileState.unreadable,
          text: '${v['text'] ?? v['error']}',
        );
      },
    ),
  );
}

/// Brings a file here, and lets the phone say what opens it.
Future<void> bring(BuildContext context, Session s, String path) async {
  say(context, 'Copying ${base(path)}…');
  final box = context.findRenderObject() as RenderBox?;
  final from = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  await attempt(context, () async {
    final b = await s.desktop.download(path: path);
    final dir = Directory(
      '${(await getTemporaryDirectory()).path}/from-desktop',
    );
    await dir.create(recursive: true);
    final f = File('${dir.path}/${base(path)}');
    await f.writeAsBytes(b);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(f.path)], sharePositionOrigin: from),
    );
  });
}

class _Picture extends StatelessWidget {
  const _Picture({required this.session, required this.path});
  final Session session;
  final String path;
  @override
  Widget build(BuildContext context) => Scaffold(
    extendBodyBehindAppBar: true,
    appBar: TopBar(
      title: base(path),
      subtitle: up(path),
      actions: [
        Builder(
          builder: (context) => IconBtn(
            LucideIcons.share,
            label: 'Open on this phone',
            color: context.tones.text,
            onTap: () => bring(context, session, path),
          ),
        ),
      ],
    ),
    body: Loader(
      load: () => session.desktop.download(path: path),
      builder: (context, b, _) => InteractiveViewer(
        maxScale: 8,
        child: Center(child: Image.memory(b, gaplessPlayback: true)),
      ),
    ),
  );
}
