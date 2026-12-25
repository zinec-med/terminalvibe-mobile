import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'far.dart';
import 'kit.dart';

/// The desktop's window as it is now, put together from what changes.
class Feed extends ChangeNotifier {
  Feed(this.session, {this.width = 0}) {
    _run();
  }
  final Session session;
  static int _count = 0;
  final _viewer = 'phone-${DateTime.now().microsecondsSinceEpoch}-${_count++}';

  /// How many pixels are wanted across. 0: all there are.
  int width;
  bool _over = false, _asleep = false;
  int _since = 0;

  ui.Image? image;

  /// The window's own size, and how many of its pixels make one of the picture's.
  Size window = Size.zero;
  int by = 1;
  Json about = const {};
  Object? error;

  List<Json> get panes => rows(about['panes']);
  Json? pane(String id) => panes.where((p) => p['id'] == id).firstOrNull;

  /// Out of sight nothing is fetched, and the desktop paints nothing for it.
  set asleep(bool v) => _asleep = v;

  Future<void> _run() async {
    while (!_over) {
      if (_asleep) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        continue;
      }
      try {
        final l = await session.desktop.look(
          viewer: _viewer,
          since: _since,
          width: width,
        );
        if (_over) return;
        final parts = [
          for (final p in l.parts)
            (
              Rect.fromLTWH(
                p.x.toDouble(),
                p.y.toDouble(),
                p.w.toDouble(),
                p.h.toDouble(),
              ),
              await _decoded(p.bytes),
            ),
        ];
        final fresh = parts.isEmpty
            ? null
            : _joined(
                l.whole ? null : image,
                parts,
                Size(l.w + 0.0, l.h + 0.0),
              );
        for (final p in parts) {
          p.$2.dispose();
        }
        if (_over) {
          fresh?.dispose();
          return;
        }
        if (fresh != null) {
          image?.dispose();
          image = fresh;
        }
        by = l.by;
        window = Size(l.w * l.by + 0.0, l.h * l.by + 0.0);
        about = jsonDecode(l.about) as Json;
        error = null;
        _since = l.n;
        notifyListeners();
      } catch (e) {
        if (_over) return;
        error = e;
        _since = 0;
        notifyListeners();
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  }

  static Future<ui.Image> _decoded(Uint8List b) async {
    final codec = await ui.instantiateImageCodec(b);
    final f = await codec.getNextFrame();
    codec.dispose();
    return f.image;
  }

  static ui.Image _joined(ui.Image? old, List<(Rect, ui.Image)> l, Size size) {
    final r = ui.PictureRecorder(), c = Canvas(r), p = Paint();
    if (old != null) c.drawImage(old, Offset.zero, p);
    for (final (at, i) in l) {
      c.drawImage(i, at.topLeft, p);
    }
    final picture = r.endRecording();
    final image = picture.toImageSync(size.width.round(), size.height.round());
    picture.dispose();
    return image;
  }

  // ── The phone's hand ──
  final _queue = <Json>[];
  bool _sending = false;

  /// What the fingers do goes there in order; what piles up meanwhile goes together.
  void hand(Json e) {
    final last = _queue.lastOrNull;
    if (last != null && last['t'] == e['t']) {
      if (e['t'] == 'move') _queue.removeLast();
      if (e['t'] == 'wheel') {
        _queue.removeLast();
        e = {
          ...e,
          'dx': (last['dx'] as double) + (e['dx'] as double),
          'dy': (last['dy'] as double) + (e['dy'] as double),
        };
      }
    }
    _queue.add(e);
    if (!_sending) _flush();
  }

  Future<void> _flush() async {
    _sending = true;
    while (_queue.isNotEmpty && !_over) {
      final l = [..._queue];
      _queue.clear();
      try {
        await session.far.ask('hand', [l]);
      } catch (e) {
        error = e;
        _queue.clear();
        notifyListeners();
      }
    }
    _sending = false;
  }

  @override
  void dispose() {
    _over = true;
    image?.dispose();
    image = null;
    super.dispose();
  }
}

/// Which part of the window is seen: its middle in the window's pixels, and how many points one of them takes.
class Lens extends ChangeNotifier {
  Lens({this.high = false});

  /// What is lower than the box lies at its top.
  final bool high;
  Offset middle = Offset.zero;
  double zoom = 0;
  Rect? _whole;
  Size _box = Size.zero;

  /// [whole]: what can be looked at. [box]: where it is shown.
  void fit(Rect whole, Size box) {
    if (whole == _whole && box == _box) return;
    // The keyboard comes and goes: what was looked at stays in sight.
    final same = _whole == whole && box.width == _box.width;
    _whole = whole;
    _box = box;
    if (!same || zoom == 0) {
      zoom = least;
      middle = whole.center;
    }
    _keep();
  }

  double get least => _whole == null || _whole!.isEmpty
      ? 1
      : math.min(_box.width / _whole!.width, _box.height / _whole!.height);
  bool get close => zoom > least * 1.02;

  void _keep() {
    final w = _whole;
    if (w == null || w.isEmpty) return;
    zoom = zoom.clamp(least, math.max(least * 8, 3));
    double side(double at, double from, double to, double room) {
      final half = room / zoom / 2;
      return to - from <= half * 2
          ? (from + to) / 2
          : at.clamp(from + half, to - half);
    }

    middle = Offset(
      side(middle.dx, w.left, w.right, _box.width),
      high && w.height <= _box.height / zoom
          ? w.top + _box.height / zoom / 2
          : side(middle.dy, w.top, w.bottom, _box.height),
    );
  }

  void move(Offset by, double times, Offset focal) {
    final at = toWindow(focal);
    zoom *= times;
    _keep();
    // What was under the fingers stays there.
    middle = at - (focal - _box.center(Offset.zero)) / zoom - by / zoom;
    _keep();
    notifyListeners();
  }

  void show(Rect r) {
    zoom = math.min(_box.width / r.width, _box.height / r.height);
    middle = r.center;
    _keep();
    notifyListeners();
  }

  void out() {
    zoom = least;
    _keep();
    notifyListeners();
  }

  Offset toWindow(Offset p) => middle + (p - _box.center(Offset.zero)) / zoom;
  Offset toBox(Offset p) => _box.center(Offset.zero) + (p - middle) * zoom;

  /// From close up the view goes along with the pointer.
  void follow(Offset p) {
    final s = seen, m = math.min(s.width, s.height) * 0.12;
    double off(double at, double from, double to) => at < from + m
        ? at - from - m
        : at > to - m
        ? at - to + m
        : 0;
    middle += Offset(off(p.dx, s.left, s.right), off(p.dy, s.top, s.bottom));
    _keep();
    notifyListeners();
  }

  Rect get seen => Rect.fromCenter(
    center: middle,
    width: _box.width / zoom,
    height: _box.height / zoom,
  );
}

/// The picture under the fingers. A tap clicks, one finger scrolls, two look closer; held, it is the right button, or
/// drags when it moves. With a [Pane.pointer] the glass is a trackpad: one finger moves it, a tap clicks where it is,
/// two fingers scroll.
class Pane extends StatefulWidget {
  const Pane({
    super.key,
    required this.feed,
    required this.lens,
    this.only,
    this.onTouch,
    this.touch = true,
    this.pointer = false,
  });
  final Feed feed;
  final Lens lens;

  /// The part of the window that is shown, in its pixels.
  final Rect? Function()? only;
  final VoidCallback? onTouch;
  final bool touch, pointer;
  @override
  State<Pane> createState() => _PaneState();
}

class _PaneState extends State<Pane> {
  Offset? _drag;
  Offset _last = Offset.zero;
  double _scale = 1;
  int _fingers = 0;
  bool _wheel = false;
  Offset? _mark;
  Timer? _fade;

  Feed get _f => widget.feed;
  Lens get _l => widget.lens;

  // ── The pointer ──
  /// Where it is, in the window's pixels.
  Offset? _spot;
  bool _moved = false;

  /// What two fingers turned out to do.
  _Two _two = _Two.unknown;

  /// One of them has gone, the other not yet.
  bool _rest = false;
  Offset _gone = Offset.zero;

  /// Slowly it goes slower than the finger, for what is small; fast it crosses the window at once.
  void _slide(Offset by, Rect whole) {
    final gain = (0.55 + by.distance / 9).clamp(0.55, 2.2);
    final p = _spot! + by * gain / _l.zoom;
    // The window's own edge would only make it another size.
    final r = whole.deflate(6);
    _spot = Offset(p.dx.clamp(r.left, r.right), p.dy.clamp(r.top, r.bottom));
    _moved = true;
    _f.hand({'t': 'move', 'x': _spot!.dx, 'y': _spot!.dy});
    _l.close ? _l.follow(_spot!) : setState(() {});
  }

  void _click([int button = 0]) => _tap(_l.toBox(_spot!), button: button);

  Map<Type, GestureRecognizerFactory> _trackpad(Rect whole) => {
    TapGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
          TapGestureRecognizer.new,
          (g) => g.onTapUp = (_) => _click(),
        ),
    LongPressGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          LongPressGestureRecognizer.new,
          (g) => g
            ..onLongPressStart = (d) {
              HapticFeedback.mediumImpact();
              _drag = _last = d.localPosition;
              _ring(_l.toBox(_spot!));
              _held = false;
            }
            ..onLongPressMoveUpdate = (d) {
              if (_drag == null) return;
              if (!_held) {
                if ((d.localPosition - _drag!).distance < 8) return;
                _held = true;
                _last = d.localPosition;
                _f.hand({'t': 'down', 'x': _spot!.dx, 'y': _spot!.dy});
              }
              _slide(d.localPosition - _last, whole);
              _last = d.localPosition;
            }
            ..onLongPressEnd = (_) {
              if (_held) {
                _f.hand({'t': 'up', 'x': _spot!.dx, 'y': _spot!.dy});
              } else if (_drag != null) {
                _click(2);
              }
              _drag = null;
              _held = false;
            },
        ),
    ScaleGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>(
          ScaleGestureRecognizer.new,
          (g) => g
            // It has to go along from the start: small ways are what it is for.
            ..gestureSettings = const DeviceGestureSettings(touchSlop: 5)
            ..dragStartBehavior = DragStartBehavior.down
            ..onStart = (d) {
              _last = d.localFocalPoint;
              _scale = 1;
              if (d.pointerCount > 1 || !_rest) _two = _Two.unknown;
              _gone = Offset.zero;
            }
            ..onUpdate = (d) {
              final by = d.localFocalPoint - _last;
              _last = d.localFocalPoint;
              // One of two has gone: what is left isn't meant for the pointer.
              if (d.pointerCount == 1) {
                if (_two == _Two.unknown) _slide(by, whole);
                return;
              }
              _gone += by;
              if (_two == _Two.unknown) {
                if ((d.scale - 1).abs() > 0.07) {
                  _two = _Two.zoom;
                } else if (_gone.distance > 9) {
                  _two = _Two.scroll;
                }
              }
              if (_two == _Two.zoom) {
                _l.move(by, d.scale / _scale, d.localFocalPoint);
                _scale = d.scale;
              } else if (_two == _Two.scroll) {
                _f.hand({
                  't': 'wheel',
                  'x': _spot!.dx,
                  'y': _spot!.dy,
                  'dx': by.dx / _l.zoom,
                  'dy': by.dy / _l.zoom,
                });
              }
            }
            ..onEnd = (d) {
              final v = d.velocity.pixelsPerSecond;
              if (_two == _Two.scroll && v.distance > 300) {
                _fling(_l.toBox(_spot!), v);
              }
              _rest = d.pointerCount > 0 && _two != _Two.unknown;
            },
        ),
  };

  @override
  void dispose() {
    _fade?.cancel();
    super.dispose();
  }

  Json _at(String t, Offset p, [Json more = const {}]) {
    final o = _l.toWindow(p);
    return {'t': t, 'x': o.dx, 'y': o.dy, ...more};
  }

  /// Where the finger was: a small ring, as nothing answers at once over a slow net.
  void _ring(Offset p) {
    _fade?.cancel();
    setState(() => _mark = p);
    _fade = Timer(const Duration(milliseconds: 260), () {
      if (mounted) setState(() => _mark = null);
    });
  }

  void _tap(Offset p, {int button = 0}) {
    _ring(p);
    _f.hand(_at('tap', p, {'b': button}));
    widget.onTouch?.call();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => ListenableBuilder(
      listenable: Listenable.merge([_f, _l]),
      builder: (context, _) {
        final t = context.tones, size = box.biggest;
        final image = _f.image;
        if (image == null) {
          return Center(
            child: _f.error == null
                ? const Pulse(size: 26)
                : Padding(
                    padding: const EdgeInsets.all(30),
                    child: Text(
                      told(_f.error!),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: t.muted),
                    ),
                  ),
          );
        }
        final whole = widget.only?.call() ?? Offset.zero & _f.window;
        _l.fit(whole, size);
        final view = Listener(
          onPointerDown: (_) => _roll++,
          child: ClipRect(
            child: CustomPaint(
              size: size,
              painter: _Window(image, _f.by, _l.seen, whole),
              child: _mark == null
                  ? const SizedBox.expand()
                  : Stack(
                      children: [
                        Positioned(
                          left: _mark!.dx - 17,
                          top: _mark!.dy - 17,
                          child: IgnorePointer(
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: t.accent.withValues(alpha: 0.25),
                                border: Border.all(
                                  color: t.accent.withValues(alpha: 0.7),
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        );
        if (!widget.touch) return view;
        if (widget.pointer) {
          // Another pane is looked at: it is there, too.
          if (_spot == null || !whole.contains(_spot!)) _spot = whole.center;
          return RawGestureDetector(
            key: const ValueKey('trackpad'),
            behavior: HitTestBehavior.opaque,
            gestures: _trackpad(whole),
            child: Stack(
              children: [
                Positioned.fill(child: view),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _Arrow(
                        _l.toBox(_spot!),
                        '${_f.about['cursor']}',
                        t.accent,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 14,
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: _moved || _mark != null ? 0 : 1,
                      duration: const Duration(milliseconds: 260),
                      child: Center(
                        child: Glass(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 11,
                            ),
                            child: Text(
                              'Slide to move the pointer, tap to click.\nTwo fingers scroll, or look closer.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.45,
                                color: t.muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            TapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  TapGestureRecognizer.new,
                  (g) => g.onTapUp = (d) => _tap(d.localPosition),
                ),
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  LongPressGestureRecognizer
                >(
                  LongPressGestureRecognizer.new,
                  (g) => g
                    ..onLongPressStart = (d) {
                      HapticFeedback.mediumImpact();
                      _drag = d.localPosition;
                      _ring(d.localPosition);
                      _held = false;
                    }
                    ..onLongPressMoveUpdate = (d) {
                      final from = _drag;
                      if (from == null) return;
                      if (!_held) {
                        if ((d.localPosition - from).distance < 8) return;
                        _held = true;
                        _f.hand(_at('down', from));
                      }
                      _f.hand(_at('move', d.localPosition));
                    }
                    ..onLongPressEnd = (d) {
                      if (_held) {
                        _f.hand(_at('up', d.localPosition));
                      } else if (_drag != null) {
                        _tap(_drag!, button: 2);
                      }
                      _drag = null;
                      _held = false;
                    },
                ),
            ScaleGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>(
                  ScaleGestureRecognizer.new,
                  (g) => g
                    ..onStart = (d) {
                      _fingers = d.pointerCount;
                      _last = d.localFocalPoint;
                      _scale = 1;
                      _wheel = _fingers == 1;
                    }
                    ..onUpdate = (d) {
                      final by = d.localFocalPoint - _last;
                      _last = d.localFocalPoint;
                      if (d.pointerCount > 1) {
                        _wheel = false;
                        final times = d.scale / _scale;
                        _scale = d.scale;
                        _l.move(by, times, d.localFocalPoint);
                      } else if (_wheel) {
                        _f.hand(
                          _at('wheel', d.localFocalPoint, {
                            'dx': by.dx / _l.zoom,
                            'dy': by.dy / _l.zoom,
                          }),
                        );
                      }
                    }
                    ..onEnd = (d) {
                      if (!_wheel) return;
                      final v = d.velocity.pixelsPerSecond;
                      if (v.distance > 300) _fling(_last, v);
                    },
                ),
          },
          child: view,
        );
      },
    ),
  );
  bool _held = false;

  /// It rolls on after the finger has gone, until it is touched again.
  Future<void> _fling(Offset at, Offset v) async {
    final mine = ++_roll;
    for (var k = 1.0; k > 0.02 && mounted && mine == _roll; k *= 0.95) {
      final by = v * 0.016 * k / _l.zoom;
      _f.hand(_at('wheel', at, {'dx': by.dx, 'dy': by.dy}));
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
  }

  int _roll = 0;
}

enum _Two { unknown, scroll, zoom }

/// The desktop's pointer, as big at every distance. Over what can be clicked it takes the accent's colour.
class _Arrow extends CustomPainter {
  const _Arrow(this.at, this.kind, this.accent);
  final Offset at;
  final String kind;
  final Color accent;
  @override
  void paint(Canvas canvas, Size size) {
    final edge = Paint()
      ..color = const Color(0xe6000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final ink = Paint()
      ..color = const Color(0xffffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.translate(at.dx, at.dy);
    // Small enough to see what it stands on.
    canvas.scale(0.8);
    final wide = {'EwResize', 'ColResize', 'EResize', 'WResize'}.contains(kind);
    final high = {'NsResize', 'RowResize', 'NResize', 'SResize'}.contains(kind);
    if (kind == 'Text' || wide || high) {
      if (high) canvas.rotate(math.pi / 2);
      final p = Path();
      if (kind == 'Text') {
        p
          ..moveTo(-3.5, -10)
          ..quadraticBezierTo(0, -10, 0, -7)
          ..quadraticBezierTo(0, -10, 3.5, -10)
          ..moveTo(0, -7)
          ..lineTo(0, 7)
          ..moveTo(-3.5, 10)
          ..quadraticBezierTo(0, 10, 0, 7)
          ..quadraticBezierTo(0, 10, 3.5, 10);
      } else {
        p
          ..moveTo(-10, 0)
          ..lineTo(10, 0)
          ..moveTo(-6, -4)
          ..lineTo(-10, 0)
          ..lineTo(-6, 4)
          ..moveTo(6, -4)
          ..lineTo(10, 0)
          ..lineTo(6, 4);
      }
      canvas
        ..drawPath(p, edge)
        ..drawPath(p, ink);
    } else {
      final p = Path()
        ..moveTo(0, 0)
        ..lineTo(6.6, 18.4)
        ..lineTo(9.6, 10.6)
        ..lineTo(17.4, 7.6)
        ..close();
      canvas
        ..drawShadow(p, const Color(0xff000000), 3, true)
        ..drawPath(p, edge)
        ..drawPath(
          p,
          Paint()..color = kind == 'Pointer' ? accent : const Color(0xffffffff),
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Arrow old) =>
      old.at != at || old.kind != kind || old.accent != accent;
}

class _Window extends CustomPainter {
  _Window(this.image, this.by, this.seen, this.whole);
  final ui.Image image;
  final int by;
  final Rect seen, whole;
  @override
  void paint(Canvas canvas, Size size) {
    final src = seen.intersect(whole);
    if (src.isEmpty) return;
    final k = size.width / seen.width;
    canvas.drawImageRect(
      image,
      Rect.fromLTRB(
        src.left / by,
        src.top / by,
        src.right / by,
        src.bottom / by,
      ),
      Rect.fromLTRB(
        (src.left - seen.left) * k,
        (src.top - seen.top) * k,
        (src.right - seen.left) * k,
        (src.bottom - seen.top) * k,
      ),
      Paint()
        ..filterQuality = k * by >= 2
            ? FilterQuality.none
            : FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_Window old) =>
      old.image != image || old.seen != seen || old.whole != whole;
}

/// Keys for the desktop: the phone's keyboard, and above it those it doesn't have.
class Keys extends StatefulWidget {
  const Keys({
    super.key,
    required this.feed,
    required this.focus,
    this.bar = true,
  });

  /// Whether the extra keys are there, too.
  final bool bar;
  final Feed feed;
  final FocusNode focus;
  @override
  State<Keys> createState() => _KeysState();
}

class _KeysState extends State<Keys> {
  /// Something to delete, so that the keyboard tells when it is pressed.
  static const _stub = '\u200b\u200b';
  final _text = TextEditingController(text: _stub);
  final _held = <String>{};

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _key(String k) {
    HapticFeedback.selectionClick();
    widget.feed.hand({'t': 'key', 'k': k, for (final h in _held) h: true});
    if (_held.isNotEmpty) setState(_held.clear);
  }

  void _typed(String now) {
    if (_text.value.composing.isValid && !_text.value.composing.isCollapsed) {
      return;
    }
    if (now.length < _stub.length) {
      for (var i = now.length; i < _stub.length; i++) {
        widget.feed.hand({
          't': 'key',
          'k': 'Backspace',
          for (final h in _held) h: true,
        });
      }
    } else {
      final fresh = now.replaceAll('\u200b', '');
      final lines = fresh.split('\n');
      for (final (i, l) in lines.indexed) {
        if (i > 0) widget.feed.hand({'t': 'key', 'k': 'Enter'});
        if (l.isEmpty) continue;
        if (_held.any((h) => h != 'shift')) {
          for (final c in l.characters) {
            widget.feed.hand({
              't': 'key',
              'k': c,
              for (final h in _held) h: true,
            });
          }
        } else {
          widget.feed.hand({'t': 'text', 's': l});
        }
      }
      if (_held.isNotEmpty && fresh.isNotEmpty) setState(_held.clear);
    }
    _text.value = const TextEditingValue(
      text: _stub,
      selection: TextSelection.collapsed(offset: _stub.length),
    );
  }

  Widget _one(
    Tones t,
    String label, {
    String? key,
    String? hold,
    IconData? icon,
    VoidCallback? onTap,
  }) {
    final on = hold != null && _held.contains(hold);
    return Tap(
      label: label,
      scale: 0.92,
      onTap:
          onTap ??
          (hold == null
              ? () => _key(key!)
              : () =>
                    setState(() => on ? _held.remove(hold) : _held.add(hold))),
      child: Container(
        height: 38,
        constraints: const BoxConstraints(minWidth: 42),
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(horizontal: 11),
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: on ? t.accent : t.hover,
          shape: squircle(13),
        ),
        child: icon != null
            ? Icon(icon, size: 17, color: on ? t.onAccent : t.text)
            : Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: on ? t.onAccent : t.text,
                ),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones, mac = widget.feed.session.far.os == 'macos';
    return Stack(
      children: [
        // It is there for the keyboard only.
        Positioned(
          left: 0,
          top: 0,
          width: 1,
          height: 1,
          child: Opacity(
            opacity: 0,
            child: TextField(
              controller: _text,
              focusNode: widget.focus,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.multiline,
              maxLines: null,
              onChanged: _typed,
              decoration: const InputDecoration.collapsed(hintText: ''),
            ),
          ),
        ),
        SizedBox(
          height: widget.bar ? 50 : 1,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            children: [
              _one(t, 'Esc', key: 'Escape'),
              _one(t, 'Tab', key: 'Tab'),
              _one(t, 'Ctrl', hold: 'ctrl'),
              if (mac) _one(t, 'Cmd', hold: 'meta'),
              _one(t, mac ? 'Option' : 'Alt', hold: 'alt'),
              _one(t, 'Shift', hold: 'shift'),
              _one(t, 'Left', key: 'ArrowLeft', icon: LucideIcons.arrowLeft),
              _one(t, 'Up', key: 'ArrowUp', icon: LucideIcons.arrowUp),
              _one(t, 'Down', key: 'ArrowDown', icon: LucideIcons.arrowDown),
              _one(t, 'Right', key: 'ArrowRight', icon: LucideIcons.arrowRight),
              _one(t, 'Enter', key: 'Enter', icon: LucideIcons.cornerDownLeft),
              _one(
                t,
                'Paste',
                icon: LucideIcons.clipboardPaste,
                onTap: () async {
                  final c = await Clipboard.getData('text/plain');
                  if (c?.text case final s? when s.isNotEmpty) {
                    widget.feed.hand({'t': 'paste', 's': s});
                  }
                },
              ),
              for (final k in [
                'Home',
                'End',
                'PageUp',
                'PageDown',
                'Delete',
                for (var i = 1; i < 13; i++) 'F$i',
              ])
                _one(t, switch (k) {
                  'PageUp' => 'Pg up',
                  'PageDown' => 'Pg dn',
                  'Delete' => 'Del',
                  _ => k,
                }, key: k),
            ],
          ),
        ),
      ],
    );
  }
}

/// The whole window of the desktop, on the phone.
class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key, required this.session, this.tab, this.title});
  final Session session;

  /// Look at this one first.
  final String? tab;
  final String? title;
  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> with WidgetsBindingObserver {
  late final _feed = Feed(widget.session, width: 1600)..addListener(_news);
  final _lens = Lens(), _focus = FocusNode();
  String? _at;
  bool _asking = false, _touched = false;

  /// Whether there is a pointer. Not said: with the whole window, where a fingertip covers three buttons.
  bool? _pointer;
  bool get _points => _pointer ?? _at == null;
  late String? _first = widget.tab;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focus.addListener(() => setState(() {}));
    // From close up every pixel counts.
    _lens.addListener(() {
      final close = _lens.zoom * _feed.by > 1.1;
      if (close && _feed.width != 0) _feed.width = 0;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _feed.asleep = state != AppLifecycleState.resumed;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_lying) {
      _lying = false;
      _system();
    }
    _feed
      ..removeListener(_news)
      ..dispose();
    _lens.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _news() async {
    if (!mounted) return;
    final a = _feed.about;
    if (_first != null && _feed.pane(_first!) != null) {
      final id = _first!;
      _first = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _show(id));
    }
    takeCopy(context, widget.session, a);
    // The keyboard comes when a click has put the cursor somewhere.
    if (_touched && a['types'] == true && !_focus.hasFocus) {
      _touched = false;
      _focus.requestFocus();
    }
    if (a['wish'] is Json && !_asking) {
      _asking = true;
      await grant(context, widget.session, a['wish'] as Json);
      _asking = false;
    }
    if (mounted) setState(() {});
  }

  void _show(String? id) {
    HapticFeedback.selectionClick();
    setState(() => _at = id);
    final r = id == null ? null : rect(_feed.pane(id)?['at']);
    r == null ? _lens.out() : _lens.show(r);
  }

  // Upright or lying down, they stay what they are.
  final _paneKey = GlobalKey(), _keysKey = GlobalKey(), _turnKey = GlobalKey();
  bool _lying = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final now = size.width > size.height && size.width < 1000;
    if (now == _lying) return;
    _lying = now;
    _system();
  }

  /// Lying down there is no room for the phone's own bars.
  void _system() => SystemChrome.setEnabledSystemUIMode(
    _lying ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
  );

  List<Widget> _tools(Tones t) => [
    IconBtn(
      LucideIcons.mousePointer2,
      label: 'Pointer',
      color: _points ? t.accent : t.text,
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _pointer = !_points);
      },
    ),
    IconBtn(
      LucideIcons.keyboard,
      label: 'Keyboard',
      color: _focus.hasFocus ? t.accent : t.text,
      onTap: () => _focus.hasFocus ? _focus.unfocus() : _focus.requestFocus(),
    ),
    Turn(key: _turnKey, color: t.text),
  ];

  Widget _pane() => Pane(
    key: _paneKey,
    feed: _feed,
    lens: _lens,
    pointer: _points,
    onTouch: () {
      _touched = true;
      // What it had there already counts, too.
      Timer(const Duration(milliseconds: 450), _news);
    },
  );

  Future<void> _choose() => showActions(context, 'Look at', [
    (LucideIcons.monitor, 'Whole window', () => _show(null)),
    for (final p in _feed.panes)
      (kindSign('${p['kind']}'), '${p['label']}', () => _show('${p['id']}')),
  ]);

  @override
  Widget build(BuildContext context) {
    final t = context.tones, panes = _feed.panes;
    if (_lying) return _wide(t);
    final low = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      backgroundColor: t.back,
      appBar: TopBar(
        title: widget.title ?? widget.session.name,
        subtitle: '${_feed.about['workspace'] ?? 'Live window'}',
        actions: _tools(t),
      ),
      body: Column(
        children: [
          Expanded(child: _pane()),
          if (panes.isNotEmpty)
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                children: [
                  Pill(
                    icon: LucideIcons.monitor,
                    label: 'Whole window',
                    on: _at == null,
                    onTap: () => _show(null),
                  ),
                  for (final p in panes) ...[
                    const SizedBox(width: 8),
                    Pill(
                      icon: kindSign('${p['kind']}'),
                      label: '${p['label']}',
                      on: _at == p['id'],
                      onTap: () => _show('${p['id']}'),
                    ),
                  ],
                ],
              ),
            ),
          Keys(key: _keysKey, feed: _feed, focus: _focus),
          SizedBox(height: _focus.hasFocus ? 0 : low),
        ],
      ),
    );
  }

  /// Lying down the window has all the height, and what is there to press stands beside it.
  Widget _wide(Tones t) {
    final off = MediaQuery.viewPaddingOf(context);
    Widget rail(List<Widget> l, {double left = 0, double right = 0}) => Padding(
      padding: EdgeInsets.fromLTRB(left + 10, 12, right + 10, 12),
      child: Align(
        alignment: Alignment.topCenter,
        child: Glass(
          child: Column(mainAxisSize: MainAxisSize.min, children: l),
        ),
      ),
    );
    return Scaffold(
      backgroundColor: t.back,
      body: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                rail(left: off.left, [
                  IconBtn(
                    LucideIcons.chevronLeft,
                    label: 'Back',
                    size: 23,
                    color: t.text,
                    onTap: () => Navigator.maybePop(context),
                  ),
                ]),
                Expanded(child: _pane()),
                rail(right: off.right, [
                  ..._tools(t),
                  IconBtn(
                    LucideIcons.panelsTopLeft,
                    label: 'Look at',
                    color: _at == null ? t.text : t.accent,
                    onTap: _choose,
                  ),
                ]),
              ],
            ),
          ),
          Keys(key: _keysKey, feed: _feed, focus: _focus, bar: _focus.hasFocus),
        ],
      ),
    );
  }
}

/// Lays the picture down: a window is wider than high.
class Turn extends StatefulWidget {
  const Turn({super.key, this.color});
  final Color? color;
  @override
  State<Turn> createState() => _TurnState();
}

class _TurnState extends State<Turn> {
  bool _wide = false;

  @override
  void dispose() {
    if (_wide) SystemChrome.setPreferredOrientations([]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IconBtn(
    LucideIcons.rectangleHorizontal,
    label: 'Turn',
    color: _wide ? context.tones.accent : widget.color,
    onTap: () {
      setState(() => _wide = !_wide);
      SystemChrome.setPreferredOrientations(
        _wide
            ? [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : [],
      );
    },
  );
}

Rect? rect(Object? v) => v is List && v.length == 4
    ? Rect.fromLTWH(
        (v[0] as num).toDouble(),
        (v[1] as num).toDouble(),
        (v[2] as num).toDouble(),
        (v[3] as num).toDouble(),
      )
    : null;

IconData kindSign(String kind) => switch (kind) {
  'web' => LucideIcons.globe,
  'chat' => LucideIcons.messagesSquare,
  _ => LucideIcons.squareTerminal,
};
