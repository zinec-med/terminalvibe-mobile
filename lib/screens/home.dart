import 'package:material_ui/material_ui.dart';

import '../app.dart';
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
                asks: s.threads?.rows.where((r) => r.asks).length ?? 0,
                onChange: (i) => setState(() => _at = i),
                onNew: () => _at == 0
                    ? Scope.of(context).openNew()
                    : newTerminal(context, s),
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
    required this.asks,
    required this.onChange,
    required this.onNew,
  });
  final int at, asks;
  final ValueChanged<int> onChange;
  final VoidCallback onNew;
  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    final shadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: t.dark ? 0.35 : 0.1),
        blurRadius: 24,
        offset: const Offset(0, 8),
      ),
    ];
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              height: 56,
              padding: const EdgeInsets.all(4),
              decoration: ShapeDecoration(
                color: t.surface,
                shadows: shadow,
                shape: StadiumBorder(side: BorderSide(color: t.border)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, (icon, label)) in const [
                    (LucideIcons.messagesSquare, 'Threads'),
                    (LucideIcons.squareTerminal, 'Terminals'),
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
                          shape: const StadiumBorder(),
                        ),
                        child: Row(
                          children: [
                            Badge(
                              isLabelVisible: i == 0 && asks > 0,
                              smallSize: 8,
                              backgroundColor: t.warn,
                              child: Icon(
                                icon,
                                size: 19,
                                color: i == at ? t.text : t.muted,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Text(
                              label,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                                color: i == at ? t.text : t.muted,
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
        const SizedBox(width: 12),
        Tap(
          label: at == 0 ? 'New thread' : 'New terminal',
          scale: 0.92,
          onTap: onNew,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: t.accent,
              shape: BoxShape.circle,
              boxShadow: shadow,
            ),
            child: Icon(
              at == 0 ? LucideIcons.squarePen : LucideIcons.plus,
              size: at == 0 ? 21 : 24,
              color: t.onAccent,
            ),
          ),
        ),
      ],
    );
  }
}

/// Which desktop this is, and the way to another one.
class _Head extends StatelessWidget implements PreferredSizeWidget {
  const _Head({required this.session});
  final Session session;
  @override
  Size get preferredSize => const Size.fromHeight(56);
  @override
  Widget build(BuildContext context) {
    final store = Scope.of(context).store, t = context.tones;
    return Frost(
      line: false,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              const SizedBox(width: 20),
              Image.asset(
                'assets/brand/mark.png',
                width: 24,
                color: t.text,
                filterQuality: FilterQuality.medium,
                excludeFromSemantics: true,
              ),
              const SizedBox(width: 13),
              Expanded(
                child: ListenableBuilder(
                  listenable: Listenable.merge([session, store]),
                  builder: (context, _) => Align(
                    alignment: Alignment.centerLeft,
                    child: Tap(
                      onTap: () => chooseDesktop(context),
                      child: SizedBox(
                        height: 44,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                store.active?.name ?? session.status.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Semantics(
                              label: session.online
                                  ? 'Connected'
                                  : 'Not connected',
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: session.online ? t.good : t.dim,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              LucideIcons.chevronDown,
                              size: 16,
                              color: t.dim,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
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
              const SizedBox(width: 8),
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
