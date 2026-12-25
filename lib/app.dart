import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'desk/more.dart';
import 'notify.dart';
import 'screens/home.dart';
import 'screens/pair.dart';
import 'screens/thread.dart';
import 'session.dart';
import 'src/rust/api/pairing.dart';
import 'src/rust/api/types.dart';
import 'store.dart';
import 'theme.dart';
import 'themes.dart';
import 'widgets/common.dart';

/// Finds what is shared by all screens.
class Scope extends InheritedWidget {
  const Scope({super.key, required this.app, required super.child});
  final AppState app;
  static AppState of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<Scope>()!.app;
  @override
  bool updateShouldNotify(Scope old) => false;
}

class App extends StatefulWidget {
  const App({
    super.key,
    required this.store,
    required this.notifier,
    this.connect = Session.of,
    this.links = true,
  });
  final Store store;
  final Notifier notifier;

  /// Another way to a desktop, in tests.
  final Session Function(Paired p, String cacheDir) connect;
  final bool links;
  @override
  State<App> createState() => AppState();
}

class AppState extends State<App> with WidgetsBindingObserver {
  final _nav = GlobalKey<NavigatorState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<String>? _links;
  StreamSubscription<Attention>? _attention;
  Session? _session;
  bool _seen = true;
  bool _looked = false;
  late bool _locked = store.lock;
  DateTime _left = DateTime.now();

  /// The threads on the way, the shown one last.
  final threadsShown = <String>[];

  /// The home page shows the threads, not the terminals.
  bool listShown = true;

  /// On a wide screen a thread is shown beside the list, not over it.
  bool wide = false;
  final beside = ValueNotifier<Beside?>(null);

  Store get store => widget.store;
  Notifier get notifier => widget.notifier;
  Session? get session => _session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.addListener(_sync);
    _sync();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.links) {
        _links = AppLinks().stringLinkStream.listen(_linked);
      }
      notifier.start(openThread);
      if (_locked) unlock();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(_sync);
    _links?.cancel();
    _attention?.cancel();
    _session?.removeListener(_heard);
    _session?.dispose();
    beside.dispose();
    super.dispose();
  }

  /// One link at a time: to the desktop that is chosen.
  void _sync() {
    if (mounted) setState(() {}); // the theme may be another one
    final p = store.active;
    final had = _session?.paired;
    if (had?.id == p?.id && had?.token == p?.token && had?.urls == p?.urls) {
      if (p != null) _session?.paired = p;
      return _heard();
    }
    final old = _session;
    _attention?.cancel();
    old?.removeListener(_heard);
    _looked = false;
    beside.value = null;
    _session = p == null ? null : widget.connect(p, store.cacheDir);
    _session?.desktop.setAwake(on_: _seen);
    _session?.addListener(_heard);
    _attention = _session?.attention.listen(_attend);
    // What is open belongs to the other desktop.
    _nav.currentState?.popUntil((r) => r.isFirst);
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    if (p != null && store.notify) notifier.askPermission();
    if (p == null) notifier.watch('', null);
  }

  void _heard() {
    final s = _session;
    if (s == null) return;
    if (s.online && !_looked) {
      _looked = true;
      s.desktop.terminalLook().then(
        (l) {
          if (l != null) store.setLook(l);
        },
        onError: (Object _) {
          _looked = false;
        },
      );
    }
    final rows = s.threads?.rows ?? const <ThreadRow>[];
    final work = rows.where((r) => r.working && !r.asks).toList();
    final asks = rows.where((r) => r.asks).length;
    if (!store.watch || !store.notify || (work.isEmpty && asks == 0)) {
      notifier.watch('', null);
    } else {
      notifier.watch(
        [
          if (asks > 0) asks == 1 ? 'One question' : '$asks questions',
          if (work.isNotEmpty)
            work.length == 1 ? 'One agent works' : '${work.length} agents work',
        ].join(' · '),
        work.isEmpty ? s.name : work.map((r) => r.title).join(', '),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final seen = switch (state) {
      AppLifecycleState.resumed => true,
      AppLifecycleState.inactive => _seen,
      _ => false,
    };
    if (seen == _seen) return;
    _seen = seen;
    _session?.desktop.setAwake(on_: seen);
    if (!seen) {
      _left = DateTime.now();
    } else if (store.lock &&
        !_locked &&
        DateTime.now().difference(_left) > const Duration(minutes: 1)) {
      setState(() => _locked = true);
      unlock();
    }
  }

  bool _asking = false;
  Future<void> unlock() async {
    if (_asking) return;
    _asking = true;
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: 'Unlock TerminalVibe',
        persistAcrossBackgrounding: true,
      );
      if (ok && mounted) setState(() => _locked = false);
    } on LocalAuthException catch (e) {
      debugPrint('Locked: $e');
      // The phone itself has no lock any more: there is nothing to ask for.
      if (e.code == LocalAuthExceptionCode.noCredentialsSet && mounted) {
        setState(() => _locked = false);
      }
    } finally {
      _asking = false;
    }
  }

  void _attend(Attention a) {
    if (!_seen) {
      if (store.notify) notifier.show(a);
      return;
    }
    if (a.kind != AttentionKind.asks || threadsShown.lastOrNull == a.thread) {
      return;
    }
    HapticFeedback.mediumImpact();
    final context = _nav.currentContext, nav = _nav.currentState;
    if (context == null || nav == null) return;
    // The list has the question itself.
    if (a.thread != Session.secretThread &&
        listShown &&
        (wide || !nav.canPop())) {
      return;
    }
    _messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        toast(
          context.tones,
          '${a.title}\n${a.text.split('\n').first}',
          action: ('Answer', () => openThread(a.thread)),
        ),
      );
  }

  void openThread(String id) {
    if (id != Session.secretThread) return _open(Beside(id: id));
    final s = _session;
    if (s?.reach == null || threadsShown.lastOrNull == id) return;
    _nav.currentState?.push(
      MaterialPageRoute<void>(builder: (_) => SecretsScreen(session: s!)),
    );
  }

  /// A thread that begins with the first message.
  void openNew([String? folder]) => _open(Beside(folder: folder));

  void _open(Beside b) {
    final nav = _nav.currentState;
    if (_session == null || nav == null) return;
    if (wide) {
      nav.popUntil((r) => r.isFirst);
      if (b.id == null || beside.value?.id != b.id) beside.value = b;
      return;
    }
    if (b.id != null && threadsShown.lastOrNull == b.id) return;
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => ThreadScreen(id: b.id, folder: b.folder),
      ),
    );
  }

  /// `terminalvibe://connect?…`: the code was read by the phone's own camera. Any page can hold such a link, so the user
  /// is asked first.
  Future<void> _linked(String link) async {
    if (!link.startsWith('terminalvibe://')) return;
    final context = _nav.currentContext;
    if (context == null) return;
    final Invite invite;
    try {
      invite = readCode(code: link);
    } on LinkError catch (e) {
      return say(context, e.message);
    }
    final ok = await confirm(
      context,
      title: 'Pair with this desktop?',
      text:
          '${invite.urls.map(Uri.parse).map((u) => u.host).join(', ')}\n\nOnly pair with a computer of your own, from the code in its Settings.',
      action: 'Pair',
    );
    if (ok && context.mounted) await pairWith(context, invite);
  }

  Tones _tones(BuildContext context) {
    final own = themes[store.theme];
    final look = store.look == null ? null : desktopTheme(store.look!);
    final phone = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    return Tones.of(
      own ?? look?.colours ?? themes['graphite']!,
      dark: store.dark ?? (own == null ? look?.dark ?? true : phone),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _tones(context);
    return Scope(
      app: this,
      child: AnnotatedRegion(
        value: barStyle(t),
        child: MaterialApp(
          title: 'TerminalVibe',
          debugShowCheckedModeBanner: false,
          theme: appTheme(t),
          themeAnimationDuration: const Duration(milliseconds: 220),
          navigatorKey: _nav,
          scaffoldMessengerKey: _messenger,
          builder: (_, child) => _locked
              ? Stack(
                  children: [
                    // Kept as it is, but nobody sees or hears of it.
                    ExcludeSemantics(child: Offstage(child: child)),
                    _Locked(onTap: unlock),
                  ],
                )
              : child!,
          home: _session == null
              ? const PairScreen(first: true)
              : HomeScreen(key: ValueKey(_session), session: _session!),
        ),
      ),
    );
  }
}

/// What a wide screen shows beside the list: a thread, or a new one.
class Beside {
  Beside({this.id, this.folder});
  final String? id, folder;
}

class _Locked extends StatelessWidget {
  const _Locked({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: context.tones.back,
    child: Blank(
      title: 'TerminalVibe is locked',
      action: FilledButton(onPressed: onTap, child: const Text('Unlock')),
    ),
  );
}
