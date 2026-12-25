import 'dart:convert';

import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'src/rust/api/desktop.dart';
import 'src/rust/api/pairing.dart';
import 'src/rust/api/types.dart';

/// Where the keys are kept: the system's keychain, or memory in tests.
abstract class Vault {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class SystemVault implements Vault {
  static const _storage = FlutterSecureStorage(
    // Read again after a restart of the phone, as soon as it was unlocked once; never copied to another device.
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
}

class MemoryVault implements Vault {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

/// A desktop this phone was paired with.
@immutable
class Paired {
  const Paired({
    required this.id,
    required this.name,
    required this.urls,
    required this.token,
  });
  final String id, name, token;
  final List<String> urls;

  Paired copyWith({String? name, List<String>? urls, String? token}) => Paired(
    id: id,
    name: name ?? this.name,
    urls: urls ?? this.urls,
    token: token ?? this.token,
  );
  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'urls': urls,
    'token': token,
  };
  static Paired? fromJson(Object? j) => switch (j) {
    {
      'id': final String id,
      'name': final String name,
      'urls': final List<dynamic> urls,
      'token': final String token,
    } =>
      Paired(id: id, name: name, urls: urls.cast<String>(), token: token),
    _ => null,
  };
}

/// What the app remembers: desktops and a few preferences.
class Store extends ChangeNotifier {
  Store(this._vault, {required this.cacheDir});
  final Vault _vault;
  final String cacheDir;

  List<Paired> desktops = [];
  String? activeId;
  bool notify = true;

  /// Android: goes on listening while an agent works and the app is away.
  bool watch = true;

  /// Asks for the finger or the face when the app is opened.
  bool lock = false;
  double terminalSize = 11.5;

  /// One of [themes], or none: the one the desktop has.
  String? theme;

  /// Dark, light, or none: as the desktop, or the phone when a theme was chosen here.
  bool? dark;

  /// The desktop's colours when it was last seen.
  TermLook? look;

  /// Where the last thread was started.
  String? folder;

  Paired? get active =>
      desktops.where((d) => d.id == activeId).firstOrNull ??
      desktops.firstOrNull;

  Future<void> load() async {
    try {
      final j = jsonDecode(await _vault.read('store') ?? '{}');
      if (j is! Map) return;
      desktops = [
        for (final d in j['desktops'] as List? ?? [])
          if (Paired.fromJson(d) case final p?) p,
      ];
      activeId = j['active'] as String?;
      notify = j['notify'] as bool? ?? true;
      terminalSize = (j['terminalSize'] as num?)?.toDouble() ?? terminalSize;
      watch = j['watch'] as bool? ?? true;
      lock = j['lock'] as bool? ?? false;
      theme = j['theme'] as String?;
      dark = j['dark'] as bool?;
      folder = j['folder'] as String?;
      if (j['look'] case final List<dynamic> l when l.length == 20) {
        final c = l.cast<int>();
        look = TermLook(
          background: c[0],
          foreground: c[1],
          cursor: c[2],
          selection: c[3],
          palette: Uint32List.fromList(c.sublist(4)),
          cursorStyle: '',
          cursorBlink: false,
        );
      }
    } catch (e) {
      // A keychain that can't be read (restored from another phone): pair again.
      debugPrint('The saved desktops can’t be read: $e');
    }
  }

  Future<void> _save() => _vault.write(
    'store',
    jsonEncode({
      'desktops': desktops,
      'active': activeId,
      'notify': notify,
      'terminalSize': terminalSize,
      'watch': watch,
      'lock': lock,
      'theme': theme,
      'dark': dark,
      'folder': folder,
      if (look case final l?)
        'look': [
          l.background,
          l.foreground,
          l.cursor,
          l.selection,
          ...l.palette,
        ],
    }),
  );
  void _changed() {
    notifyListeners();
    _save().catchError((Object e) => debugPrint('Can’t save: $e'));
  }

  /// A desktop that is known by its key or name and address gets the new details instead of a second entry.
  Paired add(Invite invite, String name) {
    final known = desktops
        .where(
          (d) =>
              d.token == invite.token ||
              d.urls.any(invite.urls.contains) && d.name == name,
        )
        .firstOrNull;
    final p =
        known?.copyWith(urls: invite.urls, token: invite.token) ??
        Paired(
          id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
          name: name,
          urls: invite.urls,
          token: invite.token,
        );
    desktops = [
      for (final d in desktops) d.id == p.id ? p : d,
      if (known == null) p,
    ];
    activeId = p.id;
    _changed();
    return p;
  }

  void remove(Paired p) {
    desktops = desktops.where((d) => d.id != p.id).toList();
    if (activeId == p.id) activeId = desktops.firstOrNull?.id;
    forgetDesktop(cacheDir: cacheDir, id: p.id);
    _changed();
  }

  void rename(Paired p, String name) {
    desktops = [
      for (final d in desktops) d.id == p.id ? p.copyWith(name: name) : d,
    ];
    _changed();
  }

  void choose(Paired p) {
    activeId = p.id;
    _changed();
  }

  void setNotify(bool on) {
    notify = on;
    _changed();
  }

  void setWatch(bool on) {
    watch = on;
    _changed();
  }

  void setLock(bool on) {
    lock = on;
    _changed();
  }

  void setTheme(String? id) {
    theme = id;
    _changed();
  }

  void setDark(bool? on) {
    dark = on;
    _changed();
  }

  void setLook(TermLook l) {
    if (l.background == look?.background &&
        l.foreground == look?.foreground &&
        listEquals(l.palette, look?.palette)) {
      return;
    }
    look = l;
    _changed();
  }

  void setFolder(String? path) {
    folder = path;
    _changed();
  }

  void setTerminalSize(double size) {
    terminalSize = size.clamp(7, 22);
    _changed();
  }
}
