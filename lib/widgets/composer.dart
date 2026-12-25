import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../session.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';
import '../voice.dart';
import 'common.dart';
import 'picks.dart';

/// Where a message is written. The same shape as on the desktop.
class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.session,
    required this.id,
    required this.head,
    required this.ensure,
    this.open = false,
    required this.onSent,
    this.onSide,
    this.onFocus,
    this.hint = 'Ask anything. @ files, \$ skills, / commands',
  });
  final Session session;

  /// Null: the thread is made with the first message.
  final String? id;

  /// Shows all it has, used or not.
  final bool open;
  final ThreadHead? head;
  final Future<String?> Function() ensure;
  final void Function(String thread) onSent;
  final void Function(String side)? onSide;
  final VoidCallback? onFocus;
  final String hint;
  @override
  State<Composer> createState() => ComposerState();
}

class ComposerState extends State<Composer> {
  late final _text = TextEditingController(
    text: widget.session.drafts[widget.id ?? ''],
  );
  final _focus = FocusNode();
  final _photos = <Photo>[];
  bool _sending = false, _listening = false;

  // What the word at the cursor may become.
  Timer? _wait;
  List<Hint> _hints = const [];
  ({int start, int end, String sign, String word})? _word;

  bool get _working => widget.head?.working ?? false;

  @override
  void initState() {
    super.initState();
    _text.addListener(_changed);
    _focus.addListener(() {
      if (_focus.hasFocus) widget.onFocus?.call();
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      widget.session.drafts.remove(oldWidget.id ?? '');
      _keep();
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    if (_listening) Ear.stop();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _keep() => _text.text.isEmpty
      ? widget.session.drafts.remove(widget.id ?? '')
      : widget.session.drafts[widget.id ?? ''] = _text.text;

  bool _had = false;
  void _changed() {
    _keep();
    final has = _text.text.trim().isNotEmpty;
    if (has != _had) setState(() => _had = has);
    _hint();
  }

  /// Puts text where the cursor is, on lines of its own when it has several.
  void insert(String text) {
    final had = _text.text.trimRight();
    final gap = had.isEmpty
        ? ''
        : text.contains('\n')
        ? '\n\n'
        : ' ';
    _text.text = '$had$gap$text ';
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    _focus.requestFocus();
  }

  bool get empty => _text.text.trim().isEmpty && _photos.isEmpty;

  // ── Hints ──

  static final _token = RegExp(r'(?:^|\s)([@$])([^\s@]*)$|^(/)([^\s]*)$');

  void _hint() {
    final v = _text.value, at = v.selection.baseOffset;
    if (at < 0 || !v.selection.isCollapsed) return _noHints();
    final m = _token.firstMatch(v.text.substring(0, at));
    if (m == null) return _noHints();
    final sign = m[1] ?? m[3]!, word = m[2] ?? m[4]!;
    final had = _word;
    _word = (start: at - word.length - 1, end: at, sign: sign, word: word);
    if (had?.sign == sign && had?.word == word) return;
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 130), () async {
      final id = widget.id ?? await widget.ensure();
      if (id == null) return;
      try {
        final l = await widget.session.desktop.hints(
          thread: id,
          kind: switch (sign) {
            '@' => HintKind.file,
            '/' => HintKind.command,
            _ => HintKind.skill,
          },
          query: word,
        );
        if (mounted && _word?.word == word && _word?.sign == sign) {
          setState(() => _hints = l);
        }
      } catch (_) {
        // The user types on without.
      }
    });
  }

  void _noHints() {
    _word = null;
    _wait?.cancel();
    if (_hints.isNotEmpty) setState(() => _hints = const []);
  }

  void _take(Hint h) {
    final w = _word;
    if (w == null) return;
    HapticFeedback.selectionClick();
    final sign = w.sign == '/' && h.skill ? r'$' : w.sign;
    final name = h.folder && !h.name.endsWith('/') ? '${h.name}/' : h.name;
    final put = '$sign$name${h.folder ? '' : ' '}';
    _text.value = TextEditingValue(
      text: _text.text.replaceRange(w.start, w.end, put),
      selection: TextSelection.collapsed(offset: w.start + put.length),
    );
  }

  // ── Sending ──

  Future<void> send([SendMode? mode, int at = 0]) async {
    if (_sending || empty) return;
    final text = _text.text.trim(), photos = [..._photos];
    final how = mode ?? (_working ? SendMode.steer : SendMode.send);
    HapticFeedback.lightImpact();
    if (_listening) await _hush();
    if (!mounted) return;
    setState(() {
      _sending = true;
      _photos.clear();
    });
    _text.clear();
    final id = await attempt(context, () async {
      final id = widget.id ?? await widget.ensure();
      if (id == null) return null;
      final side = await widget.session.desktop.send(
        thread: id,
        text: text,
        photos: photos,
        mode: how,
        sendAt: at,
      );
      widget.session.desktop.refresh();
      if (side != null) widget.onSide?.call(side);
      return id;
    });
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (id == null) {
        // Nothing is lost: it goes back, before what was typed since.
        _text.text = _text.text.isEmpty ? text : '$text\n${_text.text}';
        _photos.insertAll(0, photos);
      }
    });
    if (id != null) widget.onSent(id);
  }

  Future<void> _modes() => showActions(context, 'Send this message', [
    if (_working)
      (
        LucideIcons.zap,
        'Now, into the running work',
        () => send(SendMode.steer),
      )
    else
      (LucideIcons.arrowUp, 'Now', () => send(SendMode.send)),
    if (_working)
      (
        LucideIcons.listPlus,
        'When the agent is done',
        () => send(SendMode.queue),
      ),
    (LucideIcons.clock, 'At a time…', _later),
    if (widget.onSide != null)
      (
        LucideIcons.messageSquareDashed,
        'As a side chat, without touching this one',
        _aside,
      ),
  ]);

  Future<void> _aside() async {
    final text = _text.text.trim();
    final side = await attempt(context, () async {
      final id = widget.id ?? await widget.ensure();
      return id == null
          ? null
          : widget.session.desktop.sideChat(thread: id, text: text);
    });
    if (side != null && mounted) {
      _text.clear();
      widget.onSide!(side);
    }
  }

  Future<void> _later() async {
    final now = DateTime.now();
    final at = await showSheet<DateTime>(
      context,
      (c) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetTitle('Send it'),
          for (final (label, t) in [
            ('In 30 minutes', now.add(const Duration(minutes: 30))),
            ('In 2 hours', now.add(const Duration(hours: 2))),
            ('Tomorrow at 9:00', DateTime(now.year, now.month, now.day + 1, 9)),
          ])
            Line(
              inset: 20,
              icon: LucideIcons.clock,
              title: label,
              subtitle: clock(c, t.millisecondsSinceEpoch),
              onTap: () => Navigator.pop(c, t),
            ),
          Line(
            inset: 20,
            icon: LucideIcons.calendarClock,
            title: 'Another time…',
            onTap: () async {
              final p = await showTimePicker(
                context: c,
                initialTime: TimeOfDay.fromDateTime(
                  now.add(const Duration(hours: 1)),
                ),
              );
              if (p == null || !c.mounted) return;
              var t = DateTime(now.year, now.month, now.day, p.hour, p.minute);
              if (t.isBefore(now)) {
                t = DateTime(
                  now.year,
                  now.month,
                  now.day + 1,
                  p.hour,
                  p.minute,
                );
              }
              Navigator.pop(c, t);
            },
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
    if (at != null) await send(SendMode.schedule, at.millisecondsSinceEpoch);
  }

  // ── Adding ──

  Future<void> _add() => showActions(context, 'Add', [
    (LucideIcons.image, 'Photos', () => _pick(ImageSource.gallery)),
    (LucideIcons.camera, 'Camera', () => _pick(ImageSource.camera)),
    (LucideIcons.atSign, 'File of the project', () => _sign('@')),
    (LucideIcons.slash, 'Command', () => _sign('/')),
    (LucideIcons.sparkles, 'Skill', () => _sign(r'$')),
  ]);

  void _sign(String s) {
    final had = _text.text;
    // A command begins the message.
    _text.value = s == '/'
        ? TextEditingValue(
            text: had.isEmpty ? '/' : '/ $had',
            selection: const TextSelection.collapsed(offset: 1),
          )
        : () {
            final t = had.isEmpty || had.endsWith(' ') ? '$had$s' : '$had $s';
            return TextEditingValue(
              text: t,
              selection: TextSelection.collapsed(offset: t.length),
            );
          }();
    _focus.requestFocus();
  }

  Future<void> _pick(ImageSource from) async {
    final picker = ImagePicker();
    try {
      final l = from == ImageSource.camera
          ? [
              ?await picker.pickImage(
                source: from,
                maxWidth: 2000,
                maxHeight: 2000,
                imageQuality: 88,
              ),
            ]
          : await picker.pickMultiImage(
              maxWidth: 2000,
              maxHeight: 2000,
              imageQuality: 88,
              limit: 8,
            );
      final photos = [
        for (final f in l) Photo(name: f.name, bytes: await f.readAsBytes()),
      ];
      if (mounted) setState(() => _photos.addAll(photos));
    } catch (e) {
      if (mounted) {
        say(
          context,
          from == ImageSource.camera
              ? 'The camera can’t be used. Is it allowed in the phone’s settings?'
              : 'The photos can’t be opened',
        );
      }
    }
  }

  // ── Speaking ──

  Future<void> _speak() async {
    HapticFeedback.mediumImpact();
    final before = _text.text.trimRight();
    setState(() => _listening = true);
    final ok = await Ear.listen(
      heard: (w) {
        if (!mounted || !_listening) return;
        _text.text = before.isEmpty ? w : '$before $w';
        _text.selection = TextSelection.collapsed(offset: _text.text.length);
      },
      ended: () {
        if (mounted) setState(() => _listening = false);
      },
    );
    if (!mounted || ok) return;
    setState(() => _listening = false);
    say(
      context,
      'Dictation isn’t available. Are the microphone and speech recognition allowed?',
    );
  }

  Future<void> _hush() async {
    setState(() => _listening = false);
    await Ear.stop();
  }

  // ── Looks ──

  @override
  Widget build(BuildContext context) {
    final t = context.tones, h = widget.head;
    final full = !empty;
    // A calm line, until it is used.
    final slim = !widget.open && !full && !_focus.hasFocus && !_listening;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 150),
          alignment: Alignment.bottomCenter,
          child: _hints.isEmpty
              ? const SizedBox(width: double.infinity)
              : _hintList(t),
        ),
        DecoratedBox(
          decoration: raised(t, 26, lift: 1.2),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_photos.isNotEmpty) _photoRow(t),
                Padding(
                  padding: slim ? const EdgeInsets.all(7) : EdgeInsets.zero,
                  child: Row(
                    children: [
                      if (slim) _tool(t, LucideIcons.plus, 'Add', _add),
                      // The key keeps the keyboard up while the rest changes around it.
                      Expanded(
                        key: const ValueKey('text'),
                        child: _field(t, slim),
                      ),
                      if (slim) ...[
                        _tool(t, LucideIcons.mic, 'Dictate', _speak),
                        const SizedBox(width: 6),
                        _button(t, full),
                      ],
                    ],
                  ),
                ),
                if (!slim)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(7, 0, 7, 7),
                    child: Row(
                      children: [
                        _tool(t, LucideIcons.plus, 'Add', _add),
                        const SizedBox(width: 4),
                        Expanded(
                          child: _listening
                              ? const _Wave()
                              : Row(
                                  children: [
                                    Flexible(child: _model(t, h)),
                                    _access(t, h),
                                  ],
                                ),
                        ),
                        if (_listening)
                          _tool(
                            t,
                            LucideIcons.check,
                            'Stop listening',
                            _hush,
                            color: t.accent,
                          )
                        else
                          _tool(t, LucideIcons.mic, 'Dictate', _speak),
                        const SizedBox(width: 6),
                        _button(t, full),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _tool(
    Tones t,
    IconData icon,
    String label,
    VoidCallback onTap, {
    Color? color,
  }) => IconBtn(
    icon,
    label: label,
    box: 40,
    size: 20,
    fill: t.hover,
    color: color ?? t.text,
    onTap: onTap,
  );

  Widget _field(Tones t, bool slim) => TextField(
    controller: _text,
    focusNode: _focus,
    minLines: 1,
    maxLines: slim ? 1 : 8,
    textCapitalization: TextCapitalization.sentences,
    keyboardType: TextInputType.multiline,
    style: const TextStyle(fontSize: 16.5, height: 1.4, letterSpacing: -0.1),
    decoration: InputDecoration(
      hintText: _listening
          ? 'Listening…'
          : _working
          ? 'Steer the work…'
          : slim
          ? 'Ask for follow-up changes'
          : widget.hint,
      hintMaxLines: 1,
      filled: false,
      isDense: true,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      contentPadding: slim
          ? const EdgeInsets.fromLTRB(12, 8, 8, 8)
          : const EdgeInsets.fromLTRB(18, 16, 18, 13),
    ),
  );

  Widget _button(Tones t, bool full) {
    final stop = _working && !full && !_sending;
    return Tap(
      label: stop ? 'Stop' : 'Send',
      scale: 0.88,
      onTap: stop
          ? () {
              HapticFeedback.mediumImpact();
              attempt(
                context,
                () => widget.session.desktop.stop(thread: widget.id!),
              );
            }
          : full
          ? send
          : null,
      onLongPress: full && !stop ? _modes : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          shape: squircle(14.5),
          color: stop
              ? t.text
              : full
              ? t.accent
              : t.hover,
        ),
        child: _sending
            ? Pulse(color: full ? t.onAccent : t.muted)
            : stop
            ? Container(
                width: 12,
                height: 12,
                decoration: ShapeDecoration(color: t.back, shape: squircle(4)),
              )
            : Icon(
                LucideIcons.arrowUp,
                size: 20,
                color: full ? t.onAccent : t.dim,
              ),
      ),
    );
  }

  Widget _model(Tones t, ThreadHead? h) => Tap(
    label: 'Model',
    onTap: () => _picks(showModels),
    child: SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (h != null) ...[
              AgentIcon(h.picks.harness, size: 16),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                h == null
                    ? 'Model'
                    : h.picks.modelName.isEmpty
                    ? h.picks.model
                    : h.picks.modelName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: h == null ? t.muted : t.text,
                ),
              ),
            ),
            if (h != null &&
                h.picks.effort.isNotEmpty &&
                h.picks.effort != 'default') ...[
              const SizedBox(width: 6),
              Text(
                effortName(h.picks.effort),
                style: TextStyle(fontSize: 14, color: t.dim),
              ),
            ],
            const SizedBox(width: 2),
            Icon(LucideIcons.chevronDown, size: 14, color: t.dim),
          ],
        ),
      ),
    ),
  );

  Widget _access(Tones t, ThreadHead? h) {
    if (h == null || h.picks.access.isEmpty) return const SizedBox();
    final (icon, color) = accessLook(t, h.picks.access);
    return IconBtn(
      icon,
      label: 'Access',
      box: 40,
      size: 17,
      color: color,
      onTap: () => _picks(showAccess),
    );
  }

  Future<void> _picks(
    Future<void> Function(BuildContext context, Session s, String thread) f,
  ) async {
    final id = widget.id ?? await widget.ensure();
    if (id != null && mounted) await f(context, widget.session, id);
  }

  Widget _photoRow(Tones t) => SizedBox(
    height: 86,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
      itemCount: _photos.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, i) => Stack(
        clipBehavior: Clip.none,
        children: [
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(16),
            child: Image.memory(
              _photos[i].bytes,
              width: 72,
              height: 72,
              cacheWidth: 220,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                width: 72,
                height: 72,
                color: t.hover,
                child: Icon(LucideIcons.image, color: t.dim),
              ),
            ),
          ),
          Positioned(
            right: -6,
            top: -6,
            child: Tap(
              label: 'Remove photo',
              onTap: () => setState(() => _photos.removeAt(i)),
              child: Container(
                width: 24,
                height: 24,
                decoration: ShapeDecoration(
                  color: t.surface,
                  shape: squircle(9, side: BorderSide(color: t.border)),
                ),
                child: Icon(LucideIcons.x, size: 13, color: t.text),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _hintList(Tones t) {
    final file = _word?.sign == '@';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      constraints: const BoxConstraints(maxHeight: 236),
      clipBehavior: Clip.antiAlias,
      decoration: raised(t, 24),
      child: ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: _hints.length,
        itemBuilder: (_, i) {
          final h = _hints[i], name = folderName(h.name);
          final dir = file && h.name.length > name.length
              ? h.name.substring(0, h.name.length - name.length)
              : '';
          return Tap(
            scale: 0.985,
            onTap: () => _take(h),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    file
                        ? (h.folder ? LucideIcons.folder : LucideIcons.file)
                        : h.skill || _word?.sign == r'$'
                        ? LucideIcons.sparkles
                        : LucideIcons.slash,
                    size: 16,
                    color: h.folder ? t.accent : t.dim,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    file ? name : h.name,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      file ? dir : h.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: t.dim),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// How loud it is, over the last moments.
class _Wave extends StatefulWidget {
  const _Wave();
  @override
  State<_Wave> createState() => _WaveState();
}

class _WaveState extends State<_Wave> {
  final _last = List.filled(28, 0.0);
  late final Timer _timer;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 70), (_) {
      setState(
        () => _last
          ..removeAt(0)
          ..add(Ear.level.value),
      );
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final v in _last)
          AnimatedContainer(
            duration: const Duration(milliseconds: 70),
            width: 3,
            height: 3 + math.min(1, v) * 22,
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            decoration: BoxDecoration(
              color: context.tones.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    ),
  );
}
