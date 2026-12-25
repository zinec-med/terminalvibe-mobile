import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../session.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';

export 'package:lucide_icons_flutter/lucide_icons.dart' show LucideIcons;

// ── Saying and asking ──

void say(BuildContext context, String text, {(String, VoidCallback)? action}) {
  final t = context.tones;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(toast(t, text, action: action));
}

SnackBar toast(Tones t, String text, {(String, VoidCallback)? action}) =>
    SnackBar(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: t.hover,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: EdgeInsets.fromLTRB(18, 4, action == null ? 18 : 6, 4),
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: t.border),
      ),
      duration: Duration(milliseconds: action == null ? 2600 : 6000),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Geist',
                  fontSize: 14.5,
                  height: 1.35,
                  color: t.text,
                ),
              ),
            ),
            if (action != null)
              Builder(
                builder: (context) => TextButton(
                  onPressed: () {
                    ScaffoldMessenger.of(context).hideCurrentSnackBar();
                    action.$2();
                  },
                  child: Text(action.$1),
                ),
              ),
          ],
        ),
      ),
    );

String told(Object e) => e is LinkError ? e.message : '$e';

/// Does it, and tells when it didn't work. Null then.
Future<T?> attempt<T>(BuildContext context, Future<T> Function() f) async {
  try {
    return await f();
  } catch (e) {
    if (context.mounted) say(context, told(e));
    return null;
  }
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
  bool danger = false,
}) async =>
    await showSheet<bool>(
      context,
      (c) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 6, 22, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              text,
              style: TextStyle(
                fontSize: 15,
                height: 1.45,
                color: c.tones.muted,
              ),
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    style: danger
                        ? FilledButton.styleFrom(
                            backgroundColor: c.tones.bad,
                            foregroundColor: c.tones.onAccent,
                          )
                        : null,
                    child: Text(action),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ) ??
    false;

/// One line of text, or [lines] of them. Null: cancelled, or nothing in it.
Future<String?> askText(
  BuildContext context, {
  required String title,
  String value = '',
  String hint = '',
  String note = '',
  String action = 'Save',
  int lines = 1,
}) async {
  final r = await showSheet<String>(
    context,
    (_) => _AskText(
      title: title,
      value: value,
      hint: hint,
      note: note,
      action: action,
      lines: lines,
    ),
  );
  final t = r?.trim();
  return t == null || t.isEmpty ? null : t;
}

class _AskText extends StatefulWidget {
  const _AskText({
    required this.title,
    required this.value,
    required this.hint,
    required this.note,
    required this.action,
    required this.lines,
  });
  final String title, value, hint, note, action;
  final int lines;
  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  late final _text = TextEditingController(text: widget.value)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.value.length,
    );
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 6, 22, 20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
        ),
        if (widget.note.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            widget.note,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: mono.copyWith(color: context.tones.muted),
          ),
        ],
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          autofocus: true,
          minLines: widget.lines,
          maxLines: widget.lines == 1 ? 1 : 8,
          decoration: InputDecoration(hintText: widget.hint),
          onSubmitted: widget.lines == 1
              ? (t) => Navigator.pop(context, t)
              : null,
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.pop(context, _text.text),
          child: Text(widget.action),
        ),
      ],
    ),
  );
}

Future<void> copy(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  unawaited(HapticFeedback.selectionClick());
  if (context.mounted) say(context, 'Copied');
}

Future<void> openUrl(BuildContext context, String url) async {
  final u = Uri.tryParse(url);
  var ok = u != null && {'http', 'https', 'mailto'}.contains(u.scheme);
  if (ok) {
    try {
      ok = await launchUrl(u, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
  }
  if (!ok && context.mounted) say(context, 'Can’t open $url');
}

/// `/home/me/projects/app` ends where it matters.
String folderName(String path) => path
    .split(RegExp(r'[/\\]'))
    .lastWhere((p) => p.isNotEmpty, orElse: () => path);

/// How the desktop calls the folder of a thread that has none.
const noProject = 'No project';

/// A project by its folder. A thread without one works in a folder of its own, with a number for a name.
String projectName(String path) =>
    RegExp(r'[/\\]\.terminalvibe[/\\]scratch[/\\][^/\\]+[/\\]?$').hasMatch(path)
    ? noProject
    : folderName(path);

/// The end of a long path says the most.
String shortPath(String path) {
  final p = path.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).toList();
  return p.length <= 3 ? path : '…/${p.sublist(p.length - 2).join('/')}';
}

String ago(int ms) {
  if (ms <= 0) return '';
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'now';
  if (d.inHours < 1) return '${d.inMinutes}m';
  if (d.inDays < 1) return '${d.inHours}h';
  if (d.inDays < 7) return '${d.inDays}d';
  return '${_months[t.month - 1]} ${t.day}${t.year == DateTime.now().year ? '' : ' ${t.year}'}';
}

const _months = [
  ...['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
  ...['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
];

String clock(BuildContext context, int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms), now = DateTime.now();
  final time = TimeOfDay.fromDateTime(t).format(context);
  final today = t.year == now.year && t.month == now.month && t.day == now.day;
  return today ? time : '${_months[t.month - 1]} ${t.day}, $time';
}

/// Time since a moment, counting on.
class Elapsed extends StatefulWidget {
  const Elapsed({super.key, required this.since, this.style});
  final int since;
  final TextStyle? style;
  @override
  State<Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends State<Elapsed> {
  late final Timer _timer;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The desktop's clock may be ahead of the phone's.
    final s = math.max(
      0,
      (DateTime.now().millisecondsSinceEpoch - widget.since) ~/ 1000,
    );
    final t = s < 60
        ? '${s}s'
        : s < 3600
        ? '${s ~/ 60}m ${s % 60}s'
        : '${s ~/ 3600}h ${s % 3600 ~/ 60}m';
    return Text(
      t,
      style: (widget.style ?? const TextStyle()).copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

// ── Things to press ──

/// Gives way under the finger.
class Tap extends StatefulWidget {
  const Tap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.label,
    this.scale = 0.97,
  });
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final String? label;
  final double scale;
  @override
  State<Tap> createState() => _TapState();
}

class _TapState extends State<Tap> {
  bool _down = false;
  void _set(bool on) {
    if (_down != on && mounted) setState(() => _down = on);
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null || widget.onLongPress != null;
    return Semantics(
      button: on,
      enabled: on,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                widget.onLongPress!();
              },
        onTapDown: on ? (_) => _set(true) : null,
        onTapUp: on ? (_) => _set(false) : null,
        onTapCancel: on ? () => _set(false) : null,
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          child: AnimatedOpacity(
            opacity: _down ? 0.72 : 1,
            duration: const Duration(milliseconds: 90),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// A button with an icon, 44 points to hit.
class IconBtn extends StatelessWidget {
  const IconBtn(
    this.icon, {
    super.key,
    required this.label,
    this.onTap,
    this.onLongPress,
    this.color,
    this.fill,
    this.size = 20,
    this.box = 44,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap, onLongPress;
  final Color? color, fill;
  final double size, box;
  @override
  Widget build(BuildContext context) => Tap(
    label: label,
    scale: 0.88,
    onTap: onTap,
    onLongPress: onLongPress,
    child: SizedBox.square(
      dimension: box,
      child: DecoratedBox(
        decoration: ShapeDecoration(color: fill, shape: squircle(box * 0.36)),
        child: Icon(icon, size: size, color: color ?? context.tones.muted),
      ),
    ),
  );
}

/// A small choice with a frame around it.
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    this.icon,
    this.leading,
    required this.label,
    this.onTap,
    this.onLongPress,
    this.on = false,
    this.color,
    this.height = 36,
    this.trailing,
    this.framed = true,
  });
  final IconData? icon, trailing;
  final Widget? leading;
  final String label;
  final VoidCallback? onTap, onLongPress;
  final bool on, framed;
  final Color? color;
  final double height;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, c = color ?? (on ? t.text : t.muted);
    return Tap(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        decoration: ShapeDecoration(
          color: on
              ? t.active
              : framed
              ? t.surface
              : null,
          shape: squircle(
            height * 0.39,
            side: framed
                ? BorderSide(
                    color: on ? t.accent.withValues(alpha: 0.45) : t.line,
                  )
                : BorderSide.none,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 7)],
            if (icon != null) ...[
              Icon(icon, size: 15, color: c),
              if (label.isNotEmpty) const SizedBox(width: 7),
            ],
            if (label.isNotEmpty)
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: c,
                  ),
                ),
              ),
            if (trailing != null) ...[
              const SizedBox(width: 4),
              Icon(trailing, size: 14, color: t.dim),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Surfaces ──

/// Lets the page fade out under what floats above it.
class Fade extends StatelessWidget {
  const Fade({super.key, required this.child, this.up = true});
  final Widget child;

  /// From the top edge; otherwise from the bottom.
  final bool up;
  @override
  Widget build(BuildContext context) {
    final back = context.tones.back;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: up ? Alignment.topCenter : Alignment.bottomCenter,
          end: up ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [back, back, back.withValues(alpha: 0)],
          stops: const [0, 0.87, 1],
        ),
      ),
      child: child,
    );
  }
}

/// A piece of glass with buttons on it.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 17});
  final Widget child;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return DecoratedBox(
      decoration: raised(t, radius, color: Colors.transparent, lift: 0.8),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: ColoredBox(
            color: t.surface.withValues(alpha: t.dark ? 0.8 : 0.86),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The top of a page: the way back, what it is, and what can be done. Nothing but its buttons is in the way of the page.
class TopBar extends StatelessWidget implements PreferredSizeWidget {
  const TopBar({
    super.key,
    this.title,
    this.subtitle,
    this.middle,
    this.actions = const [],
    this.back = true,
  });
  final String? title, subtitle;
  final Widget? middle;
  final List<Widget> actions;
  final bool back;
  static const height = 64.0;
  @override
  Size get preferredSize => const Size.fromHeight(height);
  @override
  Widget build(BuildContext context) {
    final t = context.tones, can = back && Navigator.canPop(context);
    return Fade(
      child: SafeArea(
        bottom: false,
        child: Container(
          height: height,
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
          child: Row(
            children: [
              if (can) ...[
                Glass(
                  child: IconBtn(
                    LucideIcons.chevronLeft,
                    label: 'Back',
                    size: 23,
                    color: t.text,
                    onTap: () => Navigator.maybePop(context),
                  ),
                ),
                const SizedBox(width: 13),
              ] else
                const SizedBox(width: 6),
              Expanded(
                child:
                    middle ??
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            letterSpacing: -0.2,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (subtitle?.isNotEmpty ?? false)
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: t.dim),
                          ),
                      ],
                    ),
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(width: 10),
                Glass(
                  child: SizedBox(
                    height: 44,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: actions,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Lines that belong together.
class Group extends StatelessWidget {
  const Group({super.key, required this.children, this.margin, this.color});
  final List<Widget> children;
  final EdgeInsets? margin;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Container(
      margin: margin ?? const EdgeInsets.symmetric(horizontal: 16),
      clipBehavior: Clip.antiAlias,
      decoration: raised(t, 24, color: color, lift: 0.4),
      // What a finger lights up lies on the card, not behind it on the page.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, c) in children.indexed) ...[
              if (i > 0)
                Divider(
                  indent: switch (c) {
                    Line(icon: null, leading: null, :final inset) => inset,
                    Line() => 52,
                    _ => 18,
                  },
                  color: t.line,
                ),
              c,
            ],
          ],
        ),
      ),
    );
  }
}

/// One line of a group or a sheet.
class Line extends StatelessWidget {
  const Line({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.danger = false,
    this.chevron = false,
    this.check = false,
    this.inset = 18,
    this.code = false,
  });
  final IconData? icon;
  final Widget? leading, trailing;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap, onLongPress;
  final bool danger, chevron, check;

  /// What is under the title is typed text.
  final bool code;
  final double inset;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, c = danger ? t.bad : t.text;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: inset, vertical: 9),
          child: Row(
            children: [
              if (leading != null || icon != null) ...[
                SizedBox(
                  width: 22,
                  child: Center(
                    child:
                        leading ??
                        Icon(icon, size: 19, color: danger ? t.bad : t.muted),
                  ),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w500,
                        color: onTap == null && trailing == null && !check
                            ? t.muted
                            : c,
                      ),
                    ),
                    if (subtitle?.isNotEmpty ?? false) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: code ? 2 : 4,
                        overflow: TextOverflow.ellipsis,
                        style: (code ? mono : const TextStyle()).copyWith(
                          fontSize: 13,
                          height: 1.35,
                          color: code ? t.muted : t.dim,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 12), trailing!],
              if (check) ...[
                const SizedBox(width: 12),
                Icon(LucideIcons.check, size: 19, color: t.accent),
              ],
              if (chevron) ...[
                const SizedBox(width: 8),
                Icon(LucideIcons.chevronRight, size: 18, color: t.dim),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing, this.color});
  final String text;
  final Widget? trailing;
  final Color? color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color ?? context.tones.dim,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// An empty place that says what belongs there.
class Blank extends StatelessWidget {
  const Blank({super.key, required this.title, this.text = '', this.action});
  final String title, text;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 40, 48, 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 30,
                height: 1.12,
                letterSpacing: -1.1,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (text.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                text,
                style: TextStyle(fontSize: 16, color: t.muted, height: 1.45),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 24), action!],
          ],
        ),
      ),
    );
  }
}

// ── Sheets ──

/// Comes from below and floats over the page.
Future<T?> showSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  bool tall = false,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  barrierColor: Colors.black.withValues(alpha: 0.5),
  builder: (context) {
    final t = context.tones, m = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        8,
        0,
        8,
        8 + math.max(m.viewInsets.bottom, m.viewPadding.bottom),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: (m.size.height - m.viewInsets.bottom) * (tall ? 0.9 : 0.8),
        ),
        child: Material(
          color: t.surface,
          clipBehavior: Clip.antiAlias,
          shape: squircle(30, side: BorderSide(color: t.border)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.fromLTRB(0, 9, 0, 9),
                decoration: BoxDecoration(
                  color: t.text.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Flexible(child: Builder(builder: builder)),
            ],
          ),
        ),
      ),
    );
  },
);

class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

typedef Act = (IconData, String, FutureOr<void> Function());

/// A list of actions from below. The chosen one runs after the sheet has gone.
Future<void> showActions(
  BuildContext context,
  String title,
  List<Act> actions, {
  Set<String> danger = const {},
  Widget? header,
}) async {
  final f = await showSheet<FutureOr<void> Function()>(
    context,
    (c) => SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(title),
          ?header,
          for (final (icon, label, f) in actions)
            Line(
              icon: icon,
              title: label,
              inset: 20,
              danger: danger.contains(label),
              onTap: () => Navigator.pop(c, f),
            ),
        ],
      ),
    ),
  );
  if (f != null && context.mounted) await f();
}

// ── Signs ──

class AgentIcon extends StatelessWidget {
  const AgentIcon(
    this.name, {
    super.key,
    this.size = 20,
    this.or = LucideIcons.bot,
  });

  /// The agent's program: `claude`, `codex`…
  final String name;
  final double size;

  /// For one without a logo.
  final IconData or;

  /// The logos with colours of their own; the others are drawn in the text's.
  static const _own = {'claude', 'gemini', 'qwen', 'agy', 'amp', 'aider'};

  /// The same agent under another name: the desktop's own, or the ACP Registry's.
  static const _same = {
    'antigravity': 'agy',
    'antigravity-acp': 'agy',
    'amp-acp': 'amp',
    'claude-acp': 'claude',
    'codex-acp': 'codex',
    'cursor': 'cursor-agent',
    'github-copilot-cli': 'copilot',
    'qwen-code': 'qwen',
  };

  /// Under which name an agent's picture is kept in `assets/agents`.
  static String logo(String name) => _same[name] ?? name;
  @override
  Widget build(BuildContext context) {
    final name = logo(this.name);
    final other = Icon(or, size: size, color: context.tones.muted);
    return name.isEmpty
        ? other
        : Image.asset(
            'assets/agents/$name.png',
            width: size,
            height: size,
            color: _own.contains(name) ? null : context.tones.text,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => other,
          );
  }
}

/// All agents that worked in a thread, small and beside each other.
class AgentIcons extends StatelessWidget {
  const AgentIcons(this.names, {super.key, this.size = 14});
  final List<String> names;
  final double size;

  /// More than these are only counted.
  static const most = 5;
  @override
  Widget build(BuildContext context) {
    final more = names.length - most;
    return Semantics(
      label: names.join(', '),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, n) in names.take(most).indexed)
            Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
              child: AgentIcon(n, size: size),
            ),
          if (more > 0)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text(
                '+$more',
                style: TextStyle(fontSize: 12, color: context.tones.dim),
              ),
            ),
        ],
      ),
    );
  }
}

/// Nine points that take turns: somebody works.
class Pulse extends StatefulWidget {
  const Pulse({super.key, this.size = 14, this.color});
  final double size;
  final Color? color;
  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Working',
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _Dots(_c, widget.color ?? context.tones.accent),
      ),
    ),
  );
}

class _Dots extends CustomPainter {
  _Dots(this.at, this.color) : super(repaint: at);
  final Animation<double> at;
  final Color color;
  static const _turn = [0, 1, 2, 5, 8, 7, 6, 3];
  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 3, p = Paint();
    for (var i = 0; i < 9; i++) {
      final n = _turn.indexOf(i);
      final far = n < 0 ? 0.5 : ((at.value - n / 8) % 1.0);
      final a = n < 0
          ? 0.35 + 0.3 * math.sin(at.value * 2 * math.pi).abs()
          : 0.18 + 0.82 * math.pow(1 - far, 2.2);
      p.color = color.withValues(alpha: a);
      canvas.drawCircle(
        Offset((i % 3 + 0.5) * cell, (i ~/ 3 + 0.5) * cell),
        cell * 0.34,
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_Dots old) => old.color != color;
}

/// A light that runs over words: it goes on.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child, this.on = true});
  final Widget child;
  final bool on;
  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );
  @override
  void initState() {
    super.initState();
    if (widget.on) _c.repeat();
  }

  @override
  void didUpdateWidget(Shimmer old) {
    super.didUpdateWidget(old);
    if (widget.on && !_c.isAnimating) _c.repeat();
    if (!widget.on) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !widget.on
      ? widget.child
      : AnimatedBuilder(
          animation: _c,
          child: widget.child,
          builder: (_, child) => ShaderMask(
            blendMode: BlendMode.modulate,
            shaderCallback: (r) {
              final x = _c.value * 2.4 - 0.7;
              return LinearGradient(
                colors: const [
                  Color(0x88FFFFFF),
                  Color(0xFFFFFFFF),
                  Color(0x88FFFFFF),
                ],
                stops: [
                  (x - 0.3).clamp(0.0, 1.0),
                  x.clamp(0.0, 1.0),
                  (x + 0.3).clamp(0.0, 1.0),
                ],
              ).createShader(r);
            },
            child: child,
          ),
        );
}

/// Says that there is no link, and why. Nothing while there is one.
class LinkBar extends StatelessWidget {
  const LinkBar({super.key, required this.session, this.onPair});
  final Session session;
  final VoidCallback? onPair;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final s = session.status, t = context.tones;
      final (icon, text, action) = switch (s.state) {
        LinkState.online => (null, '', null),
        LinkState.connecting => (null, 'Looking for ${session.name}…', null),
        LinkState.offline => (
          LucideIcons.wifiOff,
          'Can’t reach ${session.name}. Is it on, and on the same network?',
          ('Retry', session.desktop.refresh),
        ),
        LinkState.unpaired => (
          LucideIcons.keyRound,
          '${session.name} has a new key.',
          onPair == null ? null : ('Pair again', onPair!),
        ),
      };
      return AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        alignment: Alignment.topCenter,
        child: text.isEmpty
            ? const SizedBox(width: double.infinity)
            : Container(
                margin: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
                constraints: const BoxConstraints(minHeight: 48),
                decoration: ShapeDecoration(
                  color: icon == null ? t.surface : t.soft(t.warn),
                  shape: squircle(18),
                ),
                child: Row(
                  children: [
                    if (icon == null)
                      const Pulse()
                    else
                      Icon(icon, size: 17, color: t.warn),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        text,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.35,
                          color: icon == null ? t.muted : t.text,
                        ),
                      ),
                    ),
                    if (action case (final label, final f))
                      TextButton(onPressed: f, child: Text(label)),
                  ],
                ),
              ),
      );
    },
  );
}
