import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../desk/hub.dart';
import '../desk/spaces.dart' show newOnDesktop;
import '../session.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'pair.dart';
import 'search.dart';
import 'settings.dart';
import 'terminals.dart';
import 'thread.dart';
import 'threads.dart';

/// The list; on a wide screen, with what was chosen beside it.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.session});
  final Session session;
  @override
  Widget build(BuildContext context) {
    final app = Scope.of(context), t = context.tones;
    return LayoutBuilder(
      builder: (context, box) {
        app.wide = box.maxWidth >= 840;
        if (!app.wide) return _Lists(session: session);
        return Row(
          children: [
            SizedBox(width: 372, child: _Lists(session: session)),
            VerticalDivider(width: 1, color: t.line),
            Expanded(
              child: ValueListenableBuilder(
                valueListenable: app.beside,
                builder: (context, b, _) => ThreadScreen(
                  key: ObjectKey(b),
                  id: b?.id,
                  folder: b?.folder,
                  beside: true,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Lists extends StatefulWidget {
  const _Lists({required this.session});
  final Session session;
  @override
  State<_Lists> createState() => _ListsState();
}

class _ListsState extends State<_Lists> {
  int _at = 0;

  @override
  Widget build(BuildContext context) {
    final s = widget.session, t = context.tones;
    final low = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      extendBodyBehindAppBar: true,
      extendBody: true,
      appBar: _Head(session: s),
      body: Stack(
        children: [
          IndexedStack(
            index: _at,
            children: [
              ThreadsPage(session: s),
              TerminalsPage(session: s, shown: _at == 1),
              HubPage(session: s, shown: _at == 2),
            ],
          ),
          // What scrolls goes under it.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Container(
                height: 110 + low,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [t.back.withValues(alpha: 0), t.back],
                    stops: const [0, 0.82],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 14 + low,
            child: ListenableBuilder(
              listenable: s,
              builder: (context, _) => _Dock(
                at: _at,
                adds: _at != 2 || s.reach != null,
                secrets: s.secrets,
                asks: s.threads?.rows.where((r) => r.asks).length ?? 0,
                onChange: (i) {
                  Scope.of(context).listShown = i == 0;
                  setState(() => _at = i);
                },
                onNew: () => switch (_at) {
                  0 => Scope.of(context).openNew(),
                  1 => newTerminal(context, s),
                  _ => s.reach == null ? null : newOnDesktop(context, s),
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Dock extends StatelessWidget {
  const _Dock({
    required this.at,
    required this.adds,
    required this.asks,
    required this.secrets,
    required this.onChange,
    required this.onNew,
  });
  final int at, asks, secrets;

  /// Whether there is something new to make here.
  final bool adds;
  final ValueChanged<int> onChange;
  final VoidCallback onNew;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              height: 56,
              padding: const EdgeInsets.all(4),
              decoration: raised(t, 22, lift: 1.2),
              // While one name goes and another comes, both need room.
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (i, (icon, label)) in [
                      (LucideIcons.messagesSquare, 'Threads'),
                      (LucideIcons.squareTerminal, 'Terminals'),
                      (LucideIcons.monitor, 'Desktop'),
                    ].indexed)
                      Tap(
                        label: label,
                        onTap: () => onChange(i),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOut,
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          decoration: ShapeDecoration(
                            color: i == at
                                ? t.hover
                                : t.hover.withValues(alpha: 0),
                            shape: squircle(18),
                          ),
                          child: Row(
                            children: [
                              Badge(
                                isLabelVisible:
                                    (i == 0
                                        ? asks
                                        : i == 2
                                        ? secrets
                                        : 0) >
                                    0,
                                smallSize: 8,
                                backgroundColor: t.warn,
                                child: Icon(
                                  icon,
                                  size: 19,
                                  color: i == at ? t.text : t.muted,
                                ),
                              ),
                              // Three names don't fit beside each other.
                              AnimatedSize(
                                duration: const Duration(milliseconds: 200),
                                curve: Curves.easeOut,
                                child: i != at
                                    ? const SizedBox()
                                    : Padding(
                                        padding: const EdgeInsets.only(left: 9),
                                        child: Text(
                                          label,
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w500,
                                            color: i == at ? t.text : t.muted,
                                          ),
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (adds) ...[
          const SizedBox(width: 12),
          Tap(
            label: const [
              'New thread',
              'New terminal',
              'New on the desktop',
            ][at],
            scale: 0.92,
            onTap: onNew,
            child: Container(
              width: 56,
              height: 56,
              decoration: raised(t, 22, color: t.accent, lift: 1.2),
              child: Icon(
                at == 0 ? LucideIcons.squarePen : LucideIcons.plus,
                size: at == 0 ? 21 : 24,
                color: t.onAccent,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Which desktop this is, and the way to another one.
class _Head extends StatelessWidget implements PreferredSizeWidget {
  const _Head({required this.session});
  final Session session;
  @override
  Size get preferredSize => const Size.fromHeight(TopBar.height);
  @override
  Widget build(BuildContext context) {
    final store = Scope.of(context).store, t = context.tones;
    return Fade(
      child: SafeArea(
        bottom: false,
        child: Container(
          height: TopBar.height,
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
          child: Row(
            children: [
              Expanded(
                child: ListenableBuilder(
                  listenable: Listenable.merge([session, store]),
                  builder: (context, _) => Align(
                    alignment: Alignment.centerLeft,
                    child: Glass(
                      child: Tap(
                        onTap: () => chooseDesktop(context),
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Badge(
                                smallSize: 7,
                                alignment: const Alignment(1.35, -1.2),
                                backgroundColor: session.online
                                    ? t.good
                                    : t.dim,
                                child: Icon(
                                  LucideIcons.laptop,
                                  size: 19,
                                  color: t.text,
                                  semanticLabel: session.online
                                      ? 'Connected'
                                      : 'Not connected',
                                ),
                              ),
                              const SizedBox(width: 11),
                              Flexible(
                                child: Text(
                                  session.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    letterSpacing: -0.1,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                LucideIcons.chevronsUpDown,
                                size: 15,
                                color: t.dim,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Glass(
                child: Row(
                  children: [
                    IconBtn(
                      LucideIcons.search,
                      label: 'Search',
                      color: t.text,
                      onTap: () => openSearch(context, session),
                    ),
                    IconBtn(
                      LucideIcons.settings,
                      label: 'Settings',
                      color: t.text,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => SettingsScreen(session: session),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> chooseDesktop(BuildContext context) {
  final app = Scope.of(context), store = app.store;
  return showSheet<void>(
    context,
    (c) => SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: [
          const SheetTitle('Desktops'),
          for (final d in store.desktops)
            Line(
              inset: 20,
              icon: LucideIcons.monitor,
              title: d.name,
              subtitle: d.id == store.active?.id
                  ? linkText(app.session)
                  : d.urls.map((u) => Uri.parse(u).host).join(', '),
              check: d.id == store.active?.id,
              onTap: () {
                Navigator.pop(c);
                store.choose(d);
              },
            ),
          Line(
            inset: 20,
            icon: LucideIcons.plus,
            title: 'Add a desktop',
            onTap: () {
              Navigator.pop(c);
              Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const PairScreen()),
              );
            },
          ),
        ],
      ),
    ),
  );
}

String linkText(Session? s) => switch (s?.status.state) {
  LinkState.online => 'Connected over ${Uri.parse(s!.status.address).host}',
  LinkState.connecting => 'Connecting…',
  LinkState.unpaired => 'It has a new key: pair again',
  _ => 'Not reachable',
};
