import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../reach.dart';
import '../session.dart';
import '../theme.dart';
import '../widgets/common.dart';

export '../reach.dart';
export '../session.dart';
export '../theme.dart';
export '../widgets/common.dart';
export '../widgets/models.dart' show ChoiceTile, SheetHead, Tiles;

Future<T?> push<T>(BuildContext context, Widget page) =>
    Navigator.push<T>(context, MaterialPageRoute<T>(builder: (_) => page));

/// The desktop's icons by the names it has for them.
const _signs = <String, IconData>{
  'arrow-clockwise': LucideIcons.rotateCw,
  'arrow-counter-clockwise': LucideIcons.rotateCcw,
  'arrow-left': LucideIcons.arrowLeft,
  'arrow-line-right': LucideIcons.arrowRightToLine,
  'arrow-right': LucideIcons.arrowRight,
  'arrow-square-in': LucideIcons.squareArrowDownLeft,
  'arrow-square-out': LucideIcons.squareArrowOutUpRight,
  'arrow-up': LucideIcons.arrowUp,
  'arrows-clockwise': LucideIcons.refreshCw,
  'bell': LucideIcons.bell,
  'bell-slash': LucideIcons.bellOff,
  'book-open': LucideIcons.bookOpen,
  'brain': LucideIcons.brain,
  'bug': LucideIcons.bug,
  'camera': LucideIcons.camera,
  'caret-down': LucideIcons.chevronDown,
  'caret-right': LucideIcons.chevronRight,
  'caret-up': LucideIcons.chevronUp,
  'chart-bar': LucideIcons.chartColumn,
  'chat-circle': LucideIcons.messageCircle,
  'chat-circle-dots': LucideIcons.messageCircleMore,
  'chats-circle': LucideIcons.messagesSquare,
  'check': LucideIcons.check,
  'check-circle': LucideIcons.circleCheck,
  'clipboard-text': LucideIcons.clipboardPaste,
  'clock': LucideIcons.clock,
  'clock-counter-clockwise': LucideIcons.history,
  'cloud': LucideIcons.cloud,
  'code': LucideIcons.code,
  'coffee': LucideIcons.coffee,
  'columns': LucideIcons.columns2,
  'compass': LucideIcons.compass,
  'copy': LucideIcons.copy,
  'corners-in': LucideIcons.minimize,
  'corners-out': LucideIcons.maximize,
  'cpu': LucideIcons.cpu,
  'cube': LucideIcons.box,
  'cursor-click': LucideIcons.mousePointerClick,
  'database': LucideIcons.database,
  'desktop': LucideIcons.monitor,
  'download-simple': LucideIcons.download,
  'eye': LucideIcons.eye,
  'eye-slash': LucideIcons.eyeOff,
  'faders-horizontal': LucideIcons.slidersHorizontal,
  'file': LucideIcons.file,
  'file-diff': LucideIcons.fileDiff,
  'file-text': LucideIcons.fileText,
  'fire': LucideIcons.flame,
  'flask': LucideIcons.flaskConical,
  'folder': LucideIcons.folder,
  'folder-minus': LucideIcons.folderMinus,
  'folder-open': LucideIcons.folderOpen,
  'folder-plus': LucideIcons.folderPlus,
  'folder-simple': LucideIcons.folder,
  'folder-simple-plus': LucideIcons.folderPlus,
  'gear': LucideIcons.settings,
  'gear-six': LucideIcons.settings,
  'git-branch': LucideIcons.gitBranch,
  'git-fork': LucideIcons.gitFork,
  'git-pull-request': LucideIcons.gitPullRequest,
  'globe': LucideIcons.globe,
  'heart': LucideIcons.heart,
  'house': LucideIcons.house,
  'image': LucideIcons.image,
  'infinity': LucideIcons.infinity,
  'info': LucideIcons.info,
  'key': LucideIcons.key,
  'keyboard': LucideIcons.keyboard,
  'layout-dashboard': LucideIcons.layoutDashboard,
  'leaf': LucideIcons.leaf,
  'lightning': LucideIcons.zap,
  'link': LucideIcons.link,
  'list': LucideIcons.list,
  'list-checks': LucideIcons.listChecks,
  'lock': LucideIcons.lock,
  'lock-open': LucideIcons.lockOpen,
  'lock-simple': LucideIcons.lock,
  'lock-simple-open': LucideIcons.lockOpen,
  'magic-wand': LucideIcons.wandSparkles,
  'magnifying-glass': LucideIcons.search,
  'magnifying-glass-minus': LucideIcons.zoomOut,
  'magnifying-glass-plus': LucideIcons.zoomIn,
  'microphone': LucideIcons.mic,
  'minus': LucideIcons.minus,
  'moon': LucideIcons.moon,
  'music-note': LucideIcons.music,
  'note-pencil': LucideIcons.squarePen,
  'package': LucideIcons.package,
  'paint-brush': LucideIcons.paintbrush,
  'palette': LucideIcons.palette,
  'paper-plane-tilt': LucideIcons.send,
  'paperclip': LucideIcons.paperclip,
  'pause': LucideIcons.pause,
  'pencil-simple': LucideIcons.pencil,
  'picture-in-picture': LucideIcons.pictureInPicture2,
  'play': LucideIcons.play,
  'plus': LucideIcons.plus,
  'puzzle-piece': LucideIcons.puzzle,
  'push-pin': LucideIcons.pin,
  'push-pin-simple': LucideIcons.pin,
  'push-pin-slash': LucideIcons.pinOff,
  'question': LucideIcons.circleQuestionMark,
  'quotes': LucideIcons.quote,
  'reply': LucideIcons.reply,
  'robot': LucideIcons.bot,
  'rocket': LucideIcons.rocket,
  'rows': LucideIcons.rows2,
  'selection': LucideIcons.textSelect,
  'selection-all': LucideIcons.textSelect,
  'server': LucideIcons.server,
  'shield': LucideIcons.shield,
  'shield-slash': LucideIcons.shieldOff,
  'shopping-cart': LucideIcons.shoppingCart,
  'sparkle': LucideIcons.sparkles,
  'speaker-high': LucideIcons.volume2,
  'speaker-slash': LucideIcons.volumeX,
  'squares-four': LucideIcons.layoutGrid,
  'stack': LucideIcons.layers,
  'star': LucideIcons.star,
  'stop': LucideIcons.square,
  'stop-circle': LucideIcons.circleStop,
  'sun': LucideIcons.sun,
  'target': LucideIcons.target,
  'terminal': LucideIcons.terminal,
  'terminal-window': LucideIcons.squareTerminal,
  'trash': LucideIcons.trash2,
  'tree-structure': LucideIcons.network,
  'user': LucideIcons.user,
  'users': LucideIcons.users,
  'warning': LucideIcons.triangleAlert,
  'warning-circle': LucideIcons.circleAlert,
  'wrench': LucideIcons.wrench,
  'x': LucideIcons.x,
  'x-circle': LucideIcons.circleX,
  'x-square': LucideIcons.squareX,
};
IconData? sign(Object? name) => _signs[name];

/// Those that say something about a workspace.
const workspaceSigns = [
  'terminal-window',
  'code',
  'globe',
  'folder',
  'git-branch',
  'database',
  'server',
  'cloud',
  'cpu',
  'package',
  'bug',
  'flask',
  'rocket',
  'robot',
  'sparkle',
  'lightning',
  'fire',
  'leaf',
  'star',
  'heart',
  'house',
  'book-open',
  'note-pencil',
  'paint-brush',
  'palette',
  'image',
  'music-note',
  'camera',
  'chart-bar',
  'shopping-cart',
  'users',
  'key',
  'lock',
  'wrench',
  'puzzle-piece',
  'compass',
  'target',
  'brain',
  'coffee',
  'moon',
];

Color? paint(Object? hex) {
  if (hex is! String || !hex.startsWith('#') || hex.length != 7) return null;
  final v = int.tryParse(hex.substring(1), radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

/// The last part of a path, whichever way it slashes.
String base(String path) {
  final l = path.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty);
  return l.isEmpty ? path : l.last;
}

String size(num b) => b < 1024
    ? '$b B'
    : b < 1 << 20
    ? '${(b / 1024).toStringAsFixed(0)} KB'
    : b < 1 << 30
    ? '${(b / (1 << 20)).toStringAsFixed(1)} MB'
    : '${(b / (1 << 30)).toStringAsFixed(1)} GB';

/// A page of the desktop's: what floats above it, and a list that can be pulled to look again.
class DeskPage extends StatelessWidget {
  const DeskPage({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    required this.children,
    this.onRefresh,
    this.foot,
  });
  final String title;
  final String? subtitle;
  final List<Widget> actions, children;
  final Future<void> Function()? onRefresh;
  final Widget? foot;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: TopBar(title: title, subtitle: subtitle, actions: actions),
      bottomNavigationBar: foot,
      body: Builder(
        builder: (context) {
          final pad = MediaQuery.paddingOf(context);
          // On a tablet, lines as long as the screen are hard to follow.
          final side = math.max(
            0.0,
            (MediaQuery.sizeOf(context).width - 720) / 2,
          );
          final list = ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              side,
              pad.top + 4,
              side,
              (foot == null ? pad.bottom : 0) + 32,
            ),
            children: children,
          );
          return onRefresh == null
              ? list
              : RefreshIndicator(
                  edgeOffset: pad.top,
                  color: t.accent,
                  backgroundColor: t.surface,
                  onRefresh: onRefresh!,
                  child: list,
                );
        },
      ),
    );
  }
}

/// Fetches something, shows that it does, and says what went wrong.
class Loader<T> extends StatefulWidget {
  const Loader({
    super.key,
    required this.load,
    required this.builder,
    this.every,
  });
  final Future<T> Function() load;
  final Widget Function(BuildContext, T, Future<void> Function() again) builder;

  /// How often to look again while it is shown.
  final Duration? every;
  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  T? _got;
  Object? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _timer?.cancel();
    try {
      final v = await widget.load();
      if (!mounted) return;
      setState(() {
        _got = v;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      // What is there stays: it was right a moment ago.
      if (_got != null && widget.every == null) say(context, told(e));
      setState(() => _error = e);
    }
    if (widget.every case final d?) {
      _timer = Timer(d, () {
        TickerMode.valuesOf(context).enabled ? _load() : _wait();
      });
    }
  }

  void _wait() {
    _timer = Timer(widget.every!, () {
      TickerMode.valuesOf(context).enabled ? _load() : _wait();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_got case final v?) return widget.builder(context, v, _load);
    if (_error == null) {
      return const SizedBox(height: 320, child: Center(child: Pulse(size: 24)));
    }
    return Blank(
      title: 'That didn’t work',
      text: told(_error!),
      action: FilledButton(
        onPressed: () {
          setState(() => _error = null);
          _load();
        },
        child: const Text('Try again'),
      ),
    );
  }
}

class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.margin = const EdgeInsets.fromLTRB(16, 4, 16, 12),
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final EdgeInsets margin;
  @override
  Widget build(BuildContext context) => Padding(
    padding: margin,
    child: TextField(
      controller: controller,
      autocorrect: false,
      textInputAction: TextInputAction.search,
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: Icon(
          LucideIcons.search,
          size: 18,
          color: context.tones.dim,
        ),
      ),
    ),
  );
}

/// A few choices beside each other, one of them on.
class Segments extends StatelessWidget {
  const Segments({
    super.key,
    required this.items,
    required this.at,
    required this.onPick,
    this.margin = const EdgeInsets.fromLTRB(16, 4, 16, 12),
  });
  final List<(String, String)> items;
  final String at;
  final ValueChanged<String> onPick;
  final EdgeInsets margin;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Container(
      margin: margin,
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(
        color: t.text.withValues(alpha: 0.055),
        shape: squircle(18),
      ),
      child: Row(
        children: [
          for (final (id, name) in items)
            Expanded(
              child: Tap(
                onTap: () => onPick(id),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: 38,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: id == at
                        ? (t.dark ? t.hover : t.surface)
                        : t.hover.withValues(alpha: 0),
                    shape: squircle(14),
                  ),
                  child: Text(
                    name,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: id == at ? t.text : t.muted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Little words on a tint: a state, a number.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = color ?? context.tones.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: ShapeDecoration(
        color: c.withValues(alpha: 0.14),
        shape: squircle(8),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c),
      ),
    );
  }
}

/// The desktop's reach where it must be there: such pages are only offered then.
extension ReachOf on Session {
  Reach get far => reach!;
}

/// A line of the index: what there is, and how it stands with it now.
class IndexLine extends StatelessWidget {
  const IndexLine(
    this.name,
    this.now, {
    super.key,
    this.below = '',
    this.extra = '',
    this.ink,
    this.last = false,
    required this.onTap,
  });
  final String name, now, extra;

  /// Small, under the name: what is in there.
  final String below;
  final Color? ink;
  final bool last;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 58),
        padding: EdgeInsets.symmetric(vertical: below.isEmpty ? 0 : 13),
        margin: const EdgeInsets.symmetric(horizontal: 22),
        decoration: last
            ? null
            : BoxDecoration(
                border: Border(bottom: BorderSide(color: t.line)),
              ),
        child: Row(
          children: [
            Flexible(
              flex: now.isEmpty ? 1 : 0,
              fit: now.isEmpty ? FlexFit.tight : FlexFit.loose,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 22,
                      letterSpacing: -0.7,
                      fontWeight: FontWeight.w500,
                      color: ink ?? t.text,
                    ),
                  ),
                  if (below.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      below,
                      style: TextStyle(fontSize: 13.5, color: t.muted),
                    ),
                  ],
                ],
              ),
            ),
            if (now.isNotEmpty) ...[
              const SizedBox(width: 20),
              Expanded(
                child: Text(
                  now,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: mono.copyWith(fontSize: 13, color: ink ?? t.muted),
                ),
              ),
            ],
            if (extra.isNotEmpty) ...[
              const SizedBox(width: 9),
              Text(extra, style: mono.copyWith(fontSize: 13, color: t.warn)),
            ],
          ],
        ),
      ),
    );
  }
}
