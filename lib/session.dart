import 'dart:async';

import 'package:flutter/foundation.dart';

import 'reach.dart';
import 'src/rust/api/desktop.dart';
import 'src/rust/api/types.dart';
import 'store.dart';

/// The link to one desktop, as the screens watch it.
class Session extends ChangeNotifier {
  Session(this.desktop, this.paired) {
    status = desktop.status();
    if (online) _look();
    _subs = [
      desktop.watchStatus().listen((s) {
        final back = s.state == LinkState.online && !online;
        status = s;
        if (back) {
          _look();
          icons.again();
        }
        notifyListeners();
      }),
      desktop.watchThreads().listen((t) {
        threads = t;
        notifyListeners();
      }),
      desktop.watchAttention().listen(_attention.add),
    ];
  }
  factory Session.of(Paired p, String cacheDir) => Session(
    Desktop.connect(
      id: p.id,
      name: p.name,
      urls: p.urls,
      token: p.token,
      cacheDir: cacheDir,
    ),
    p,
  );

  final Desktop desktop;
  late final icons = ProjectIcons(desktop);

  /// As the phone calls it: it can be renamed here.
  Paired paired;
  late final List<StreamSubscription<void>> _subs;
  final _attention = StreamController<Attention>.broadcast();
  final _open = <String, (ThreadStore, int)>{};

  late LinkStatus status;
  Threads? threads;

  /// None: an older desktop, or it wasn't asked yet ([asked]).
  Reach? reach;
  bool asked = false;

  /// Asks once more, after something was done there.
  Future<void> lookAgain() async {
    if (online) await _look();
  }

  /// Asked whenever it comes back: it may have been updated since.
  Future<void> _look() async {
    try {
      final r = await Reach.of(desktop);
      if (_over) return;
      asked = true;
      // What was copied before is none of the phone's.
      final v = r == null ? null : await r.ask('state') as Json;
      if (_over) return;
      copied = switch (v?['copied']) {
        {'n': final int n} => n,
        _ => 0,
      };
      reach = r;
      notifyListeners();
      _timer?.cancel();
      if (r == null) return;
      _timer = Timer.periodic(const Duration(seconds: 8), (_) => _heed());
      await _heed();
    } on LinkError {
      // It is gone again: then the next time. Or it was busy.
      if (_over || !online) return;
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 5), _look);
    }
  }

  Timer? _timer;
  bool _over = false;

  /// How many passwords and keys agents wait for.
  int secrets = 0;

  /// An agent that asks for a secret waits five minutes, wherever the user is.
  Future<void> _heed() async {
    final r = reach;
    if (r == null || !online || _over) return;
    try {
      final n = (await r.ask('state') as Json)['secrets'];
      if (_over || n is! int || n == secrets) return;
      final more = n > secrets;
      secrets = n;
      notifyListeners();
      if (!more) return;
      final l = await r.ask('secrets') as List;
      if (_over || l.isEmpty) return;
      final q = l.last as Json;
      _attention.add(
        Attention(
          kind: AttentionKind.asks,
          thread: secretThread,
          title: '${q['from']} asks for ${q['name']}',
          text: '${q['reason'] ?? ''}',
        ),
      );
    } on LinkError {
      // The next time, then.
    }
  }

  /// Stands for the page of secrets where a thread's id is expected.
  static const secretThread = 'terminalvibe:secrets';

  /// Which of the things copied on the desktop is on the phone already.
  int copied = 0;

  /// Has the thread's name in this moment, when the list has it.
  ThreadRow? row(String id) =>
      threads?.rows.where((r) => r.id == id).firstOrNull;

  /// What was typed and not sent, by thread.
  final drafts = <String, String>{};

  Stream<Attention> get attention => _attention.stream;
  String get name => paired.name.isEmpty ? status.name : paired.name;
  bool get online => status.state == LinkState.online;

  /// The same thread may be on the way back more than once: they share it.
  ThreadStore open(String id) {
    final had = _open[id];
    final store = had?.$1 ?? ThreadStore(desktop, id);
    _open[id] = (store, (had?.$2 ?? 0) + 1);
    return store;
  }

  void leave(String id) {
    final had = _open[id];
    if (had == null) return;
    if (had.$2 > 1) {
      _open[id] = (had.$1, had.$2 - 1);
    } else {
      _open.remove(id);
      had.$1.dispose();
    }
  }

  @override
  void dispose() {
    _over = true;
    _timer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    for (final t in _open.values) {
      t.$1.dispose();
    }
    _open.clear();
    _attention.close();
    icons.dispose();
    desktop.close();
    super.dispose();
  }
}

/// A chat, kept up to date while it is open.
class ThreadStore extends ChangeNotifier {
  ThreadStore(this.desktop, this.id) {
    _sub = desktop.watchThread(id: id).listen((u) {
      gone = u.gone;
      old = u.old;
      if (!u.gone) {
        head = u.head;
        entries = [...entries.take(u.from), ...u.entries];
      }
      notifyListeners();
    });
  }
  final Desktop desktop;
  final String id;
  late final StreamSubscription<void> _sub;

  ThreadHead? head;
  List<Entry> entries = const [];

  /// From the last visit: the desktop hasn't answered yet.
  bool old = false;

  /// The desktop has no such thread any more.
  bool gone = false;

  @override
  void dispose() {
    _sub.cancel();
    desktop.unwatchThread(id: id);
    super.dispose();
  }
}

/// The projects' logos, each asked for once: a list that scrolls shows them again and again.
class ProjectIcons extends ChangeNotifier {
  ProjectIcons(this._desktop);
  final Desktop _desktop;
  final _got = <String, Uint8List?>{};
  final _asked = <String>{};
  bool _over = false;

  /// None: not here yet, or the project has none.
  Uint8List? of(String folder) {
    if (!_got.containsKey(folder) && _asked.add(folder)) {
      unawaited(_ask(folder));
    }
    return _got[folder];
  }

  /// Those that couldn't be had while it was away are asked for again.
  void again() {
    _asked.removeWhere((f) => !_got.containsKey(f));
    notifyListeners();
  }

  Future<void> _ask(String folder) async {
    try {
      _got[folder] = await _desktop.projectIcon(folder: folder);
      if (!_over && _got[folder] != null) notifyListeners();
    } catch (_) {
      // Then when the desktop is there again.
    }
  }

  @override
  void dispose() {
    _over = true;
    super.dispose();
  }
}
