// The app, already paired with the desktop of tool/e2e/desktop.sh, and driven over HTTP, to look at its screens:
//
//   flutter run -d linux -t tool/e2e/app.dart     with TV_E2E_URL and TV_E2E_TOKEN set
//   curl 'localhost:17700/tap?text=Settings'      a text, or ?label= what a screen reader says, or ?at=x,y
//   curl 'localhost:17700/shot' > screen.png
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:terminalvibe_mobile/app.dart';
import 'package:terminalvibe_mobile/notify.dart';
import 'package:terminalvibe_mobile/src/rust/frb_generated.dart';
import 'package:terminalvibe_mobile/store.dart';
import 'package:xterm/xterm.dart';

final _errors = <String>[];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  debugDefaultTargetPlatformOverride =
      Platform.environment['TV_E2E_IOS'] == null
      ? TargetPlatform.android
      : TargetPlatform.iOS;
  final report = FlutterError.onError;
  FlutterError.onError = (e) {
    _errors.add(e.exceptionAsString());
    report?.call(e);
  };
  await RustLib.init();
  final env = Platform.environment;
  final store = Store(
    MemoryVault(),
    cacheDir: Directory.systemTemp.createTempSync('tv').path,
  );
  if (env['TV_E2E_FIRST'] == null) {
    store.desktops = [
      Paired(
        id: 'e2e',
        name: 'studio',
        urls: [env['TV_E2E_URL']!],
        token: env['TV_E2E_TOKEN']!,
      ),
    ];
  }
  runApp(
    _Phone(
      child: App(store: store, notifier: Notifier(), links: false),
    ),
  );
  final server = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    int.parse(env['TV_E2E_PORT'] ?? '17700'),
  );
  final at = LiveWidgetController(WidgetsBinding.instance);
  await for (final r in server) {
    try {
      await _do(at, store, r);
    } catch (e) {
      r.response
        ..statusCode = 500
        ..write(e);
    }
    unawaited(r.response.close());
  }
}

/// The insets of a phone, and its clock.
class _Phone extends StatelessWidget {
  const _Phone({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final m = MediaQueryData.fromView(View.of(context));
    const edge = EdgeInsets.only(top: 50, bottom: 24);
    return MediaQuery(
      data: m.copyWith(
        padding: edge,
        viewPadding: edge,
        textScaler: TextScaler.linear(
          double.parse(Platform.environment['TV_E2E_TEXT'] ?? '1'),
        ),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            child,
            const Positioned(
              top: 17,
              left: 34,
              child: IgnorePointer(
                child: DefaultTextStyle(
                  style: TextStyle(
                    fontFamily: 'Geist',
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF888E9B),
                  ),
                  child: Text('9:41'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _do(LiveWidgetController at, Store store, HttpRequest r) async {
  final q = r.uri.queryParameters;
  Finder f() => switch (q) {
    {'text': final t} => find.text(t).hitTestable(),
    {'has': final t} => find.textContaining(t).hitTestable(),
    {'label': final t} => find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == t,
    ),
    _ => find.byType(EditableText),
  };
  Offset point() {
    if (q['at']?.split(',') case [final x, final y]) {
      return Offset(double.parse(x), double.parse(y));
    }
    final l = f().evaluate();
    if (l.isEmpty) throw 'not on the screen: $q';
    return at.getCenter(f().at(q['last'] == null ? 0 : l.length - 1));
  }

  switch (r.uri.path) {
    case '/tap':
      await at.tapAt(point());
    case '/hold':
      await at.longPressAt(point());
    case '/type':
      // The one with the cursor, or the last that came.
      final all = at
          .stateList<EditableTextState>(find.byType(EditableText))
          .toList();
      final e = all.lastWhere(
        (e) => e.widget.focusNode.hasFocus,
        orElse: () => all.last,
      );
      e.userUpdateTextEditingValue(
        TextEditingValue(
          text: q['value']!,
          selection: TextSelection.collapsed(offset: q['value']!.length),
        ),
        SelectionChangedCause.keyboard,
      );
    case '/keys':
      at
          .widget<TerminalView>(find.byType(TerminalView))
          .terminal
          .textInput(q['value']!);
    case '/drag':
      final d = q['by']!.split(',').map(double.parse).toList();
      await at.dragFrom(point(), Offset(d[0], d[1]));
    // Two fingers: `by` moves both, `times` takes them apart.
    case '/two':
      final d = (q['by'] ?? '0,0').split(',').map(double.parse).toList();
      final times = double.parse(q['times'] ?? '1'), m = point();
      const half = Offset(50, 0);
      final a = await at.startGesture(m - half, pointer: 71);
      final b = await at.startGesture(m + half, pointer: 72);
      for (var i = 1; i <= 20; i++) {
        final to = m + Offset(d[0], d[1]) * (i / 20);
        final out = half * (1 + (times - 1) * i / 20);
        await a.moveTo(to - out);
        await b.moveTo(to + out);
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
    case '/set':
      if (q['theme'] case final t?) store.setTheme(t.isEmpty ? null : t);
      if (q['dark'] case final d?) store.setDark(d.isEmpty ? null : d == '1');
    case '/errors':
      r.response.write(_errors.join('\n---\n'));
      _errors.clear();
    case '/shot':
      final view = RendererBinding.instance.renderViews.first;
      final layer = view.debugLayer! as OffsetLayer;
      final image = await layer.toImage(
        Offset.zero & view.size * view.flutterView.devicePixelRatio,
      );
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      r.response.headers.contentType = ContentType('image', 'png');
      r.response.add(png!.buffer.asUint8List());
  }
}
