import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../session.dart';
import '../store.dart';
import '../theme.dart';
import '../themes.dart';
import '../widgets/common.dart';
import 'home.dart';
import 'pair.dart';

const version = '0.1.0';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) {
    final app = Scope.of(context), store = app.store;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const TopBar(title: 'Settings'),
      body: ListenableBuilder(
        listenable: Listenable.merge([store, session]),
        builder: (context, _) {
          final t = context.tones, pad = MediaQuery.paddingOf(context);
          return ListView(
            padding: EdgeInsets.fromLTRB(0, pad.top, 0, pad.bottom + 32),
            children: [
              const SectionTitle('Desktops'),
              Group(
                children: [
                  for (final d in store.desktops)
                    Line(
                      icon: LucideIcons.monitor,
                      title: d.name,
                      subtitle: d.id == store.active?.id
                          ? linkText(app.session)
                          : d.urls.map((u) => Uri.parse(u).host).join(', '),
                      check: d.id == store.active?.id,
                      onTap: () => _desktop(context, store, d),
                    ),
                  Line(
                    icon: LucideIcons.plus,
                    title: 'Add a desktop',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const PairScreen(),
                      ),
                    ),
                  ),
                ],
              ),
              const SectionTitle('Look'),
              _themes(context, store),
              const SizedBox(height: 12),
              _mode(context, store),
              const SectionTitle('Notifications'),
              Group(
                children: [
                  _switch(
                    LucideIcons.bell,
                    'Questions and finished work',
                    null,
                    store.notify,
                    (on) {
                      store.setNotify(on);
                      if (on) app.notifier.askPermission();
                    },
                  ),
                  if (defaultTargetPlatform == TargetPlatform.android)
                    _switch(
                      LucideIcons.radar,
                      'Keep watching',
                      'Goes on listening in the background while an agent works. The system shows a quiet notification for it.',
                      store.watch,
                      store.setWatch,
                    ),
                ],
              ),
              const SectionTitle('Security'),
              Group(
                children: [
                  _switch(
                    LucideIcons.fingerprintPattern,
                    'Lock the app',
                    'Asks for your face, finger or code',
                    store.lock,
                    (on) => _lock(context, store, on),
                  ),
                ],
              ),
              const SectionTitle('Terminal'),
              Group(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '~/projects ',
                                style: TextStyle(color: t.palette[4]),
                              ),
                              TextSpan(
                                text: r'$ ',
                                style: TextStyle(color: t.palette[2]),
                              ),
                              const TextSpan(text: 'git status'),
                            ],
                          ),
                          maxLines: 1,
                          style: mono.copyWith(fontSize: store.terminalSize),
                        ),
                        Row(
                          children: [
                            Icon(LucideIcons.aLargeSmall, color: t.dim),
                            Expanded(
                              child: Slider(
                                min: 7,
                                max: 22,
                                divisions: 30,
                                value: store.terminalSize,
                                onChanged: (v) {
                                  HapticFeedback.selectionClick();
                                  store.setTerminalSize(v);
                                },
                              ),
                            ),
                            SizedBox(
                              width: 38,
                              child: Text(
                                store.terminalSize.toStringAsFixed(1),
                                style: TextStyle(color: t.dim),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SectionTitle('About'),
              Group(
                children: [
                  Line(
                    icon: LucideIcons.scale,
                    title: 'Licences',
                    chevron: true,
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: 'TerminalVibe',
                      applicationVersion: version,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                'TerminalVibe $version',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: t.dim),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _switch(
    IconData icon,
    String title,
    String? text,
    bool on,
    ValueChanged<bool> set,
  ) => Line(
    icon: icon,
    title: title,
    subtitle: text,
    trailing: Switch(
      value: on,
      onChanged: (v) {
        HapticFeedback.selectionClick();
        set(v);
      },
    ),
    onTap: () => set(!on),
  );

  Future<void> _lock(BuildContext context, Store store, bool on) async {
    // Only who can open it may change that.
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: on ? 'Lock TerminalVibe' : 'Don’t lock any more',
      );
      if (ok) store.setLock(on);
    } catch (_) {
      if (context.mounted) {
        say(context, 'This phone has no screen lock that could be asked for');
      }
    }
  }

  Widget _themes(BuildContext context, Store store) {
    final now = context.tones;
    final look = store.look == null ? null : desktopTheme(store.look!);
    return SizedBox(
      height: 112,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final (id, c, name) in [
            (null, look?.colours ?? themes['graphite']!, 'Desktop’s'),
            for (final e in themes.entries) (e.key, e.value, e.value.name),
          ])
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: _Swatch(
                tones: Tones.of(c, dark: now.dark),
                name: name,
                on: store.theme == id,
                onTap: () {
                  HapticFeedback.selectionClick();
                  store.setTheme(id);
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _mode(BuildContext context, Store store) {
    final t = context.tones;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(
        color: t.surface,
        shape: squircle(18, side: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          for (final (on, icon, label) in const [
            (null, LucideIcons.sunMoon, 'Automatic'),
            (true, LucideIcons.moon, 'Dark'),
            (false, LucideIcons.sun, 'Light'),
          ])
            Expanded(
              child: Tap(
                onTap: () {
                  HapticFeedback.selectionClick();
                  store.setDark(on);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 42,
                  decoration: ShapeDecoration(
                    color: store.dark == on
                        ? t.hover
                        : t.hover.withValues(alpha: 0),
                    shape: squircle(15),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 16,
                        color: store.dark == on ? t.text : t.dim,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: store.dark == on ? t.text : t.dim,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _desktop(BuildContext context, Store store, Paired d) => showActions(
    context,
    d.name,
    [
      if (d.id != store.active?.id)
        (LucideIcons.arrowLeftRight, 'Change to it', () => store.choose(d)),
      (
        LucideIcons.pencilLine,
        'Rename',
        () async {
          final n = await askText(
            context,
            title: 'Rename desktop',
            value: d.name,
          );
          if (n != null) store.rename(d, n);
        },
      ),
      (
        LucideIcons.unlink,
        'Remove',
        () async {
          final ok = await confirm(
            context,
            title: 'Remove ${d.name}?',
            text: 'This phone forgets it, with what it kept of its threads. To keep other devices out as well, make a new key in the desktop’s settings.',
            action: 'Remove',
            danger: true,
          );
          if (ok) store.remove(d);
        },
      ),
    ],
    danger: {'Remove'},
  );
}

/// A theme in small: its ground, a message, an answer, its accent.
class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.tones,
    required this.name,
    required this.on,
    required this.onTap,
  });
  final Tones tones;
  final String name;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = context.tones, c = tones;
    Widget bar(double w, Color color) => Container(
      width: w,
      height: 5,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(3),
      ),
    );
    return Tap(
      label: name,
      onTap: onTap,
      child: SizedBox(
        width: 84,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              height: 80,
              padding: const EdgeInsets.all(11),
              decoration: ShapeDecoration(
                color: c.back,
                shape: squircle(
                  20,
                  side: BorderSide(
                    color: on ? t.accent : t.border,
                    width: on ? 2 : 1,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      width: 34,
                      height: 13,
                      decoration: BoxDecoration(
                        color: c.hover,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                  const Spacer(),
                  bar(44, c.text.withValues(alpha: 0.85)),
                  const SizedBox(height: 5),
                  bar(28, c.dim),
                  const Spacer(),
                  Row(
                    children: [
                      for (final d in [c.accent, c.good, c.warn, c.bad])
                        Container(
                          width: 8,
                          height: 8,
                          margin: const EdgeInsets.only(right: 5),
                          decoration: BoxDecoration(
                            color: d,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: on ? t.text : t.dim,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
