import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/rust/api/types.dart';
import 'themes.dart';

/// A theme as it is written down: only what it says itself.
class Colours {
  const Colours({
    required this.name,
    required this.bg,
    required this.fg,
    required this.cursor,
    required this.selection,
    required this.palette,
    this.accent,
    this.border,
    this.dim,
    this.muted,
    this.sidebar,
    this.surface,
    this.hover,
    this.active,
  });
  final String name;
  final int bg, fg, cursor, selection;
  final List<int> palette;
  final int? accent, border, dim, muted, sidebar, surface, hover, active;
}

int _mix(int a, int b, double t) {
  int c(int s) =>
      ((a >> s & 255) + ((b >> s & 255) - (a >> s & 255)) * t).round();
  return c(16) << 16 | c(8) << 8 | c(0);
}

double _light(int c) => Color(0xFF000000 | c).computeLuminance();
double _contrast(int a, int b) {
  final x = _light(a), y = _light(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// The colours of the app, made of a theme the way the desktop makes them.
@immutable
class Tones extends ThemeExtension<Tones> {
  const Tones({
    required this.dark,
    required this.back,
    required this.text,
    required this.muted,
    required this.dim,
    required this.accent,
    required this.border,
    required this.line,
    required this.side,
    required this.surface,
    required this.hover,
    required this.active,
    required this.good,
    required this.warn,
    required this.bad,
    required this.cursor,
    required this.selection,
    required this.palette,
  });

  /// A theme made for the dark is turned into a light one when [dark] is false, and the other way round.
  factory Tones.of(Colours t, {required bool dark}) {
    var bg = t.bg, fg = t.fg, accent = t.accent ?? t.palette[4];
    var cursor = t.cursor, selection = t.selection, palette = t.palette;
    var muted = t.muted, dim = t.dim, border = t.border;
    final foreign = (_light(bg) < 0.4) != dark;
    if (foreign) {
      (bg, fg) = dark ? (0x10131a, 0xe8ecf4) : (0xf3f4f7, 0x1b1f2a);
      // Darker or lighter until it can be read, but still the same colour.
      int readable(int c, double ratio) {
        var h = HSLColor.fromColor(Color(0xFF000000 | c));
        h = h.withSaturation(h.saturation * 0.82);
        for (var i = 0; i <= 40; i++) {
          final l = h.lightness + (dark ? i : -i) / 40;
          final v =
              h.withLightness(l.clamp(0, 1)).toColor().toARGB32() & 0xffffff;
          if (_contrast(v, bg) >= ratio) return v;
        }
        return fg;
      }

      accent = readable(accent, 4.5);
      palette = [for (final p in palette) readable(p, 3)];
      (cursor, selection) = (accent, dark ? 0x303b55 : 0xd8dff5);
      (muted, dim, border) = dark
          ? (0xa0a9bb, 0x8994a8, 0x2a3240)
          : (0x4f596c, 0x6b7487, 0xdadee6);
    }
    // On cards and bubbles, too, which lie a little nearer to the text.
    for (var i = 0; i < 8 && _contrast(fg, bg) < 5.6; i++) {
      fg = _mix(fg, dark ? 0xffffff : 0, 0.08);
    }
    final edge = border ?? (dark ? 0x2a3240 : 0xd9dde6);
    int own(int? c, int or) => foreign ? or : c ?? or;
    Color c(int v) => Color(0xFF000000 | v);
    return Tones(
      dark: dark,
      back: c(bg),
      text: c(fg),
      muted: c(muted ?? (dark ? 0xa0a9bb : 0x505b70)),
      dim: c(dim ?? (dark ? 0x707b90 : 0x667085)),
      accent: c(accent),
      border: c(edge),
      line: c(_mix(bg, edge, 0.65)),
      // By daylight what lies on top is the whiter one.
      side: c(own(t.sidebar, dark ? _mix(bg, fg, 0.03) : 0xfafbfc)),
      surface: c(own(t.surface, dark ? _mix(bg, fg, 0.06) : 0xffffff)),
      hover: c(own(t.hover, _mix(bg, fg, dark ? 0.10 : 0.045))),
      active: c(own(t.active, _mix(bg, accent, 0.14))),
      good: c(palette[2]),
      warn: c(palette[3]),
      bad: c(dark ? 0xf07882 : 0xb52c42),
      cursor: c(cursor),
      selection: c(selection),
      palette: [for (final p in palette) c(p)],
    );
  }

  final bool dark;
  final Color back, text, muted, dim, accent, border, line, side, surface;
  final Color hover, active, good, warn, bad, cursor, selection;
  final List<Color> palette;

  /// What the user said, in the chat.
  Color get said =>
      Color.alphaBlend(accent.withValues(alpha: dark ? 0.17 : 0.13), back);

  /// A tile on a sheet, and what stands out on such a tile.
  Color get tile =>
      Color.alphaBlend(text.withValues(alpha: dark ? 0.055 : 0.04), surface);
  Color get raise =>
      dark ? Color.alphaBlend(text.withValues(alpha: 0.1), tile) : surface;

  /// What is written on the accent.
  Color get onAccent => dark ? const Color(0xFF0D1017) : Colors.white;
  Color soft(Color c) => Color.alphaBlend(c.withValues(alpha: 0.14), back);

  @override
  Tones copyWith() => this;
  @override
  Tones lerp(Tones? other, double t) => t < 0.5 ? this : other ?? this;
}

extension TonesOf on BuildContext {
  Tones get tones => Theme.of(this).extension<Tones>()!;
}

/// The theme the desktop is set to, told by its terminals. One of the known ones, or a user's own.
({String? id, Colours colours, bool dark}) desktopTheme(TermLook l) {
  final bg = l.background & 0xffffff, fg = l.foreground & 0xffffff;
  final palette = [for (final p in l.palette) p & 0xffffff];
  final dark = _light(bg) < 0.4;
  for (final e in themes.entries) {
    if (e.value.bg == bg && e.value.fg == fg) {
      return (id: e.key, colours: e.value, dark: dark);
    }
  }
  final colours = Colours(
    name: 'The desktop’s',
    bg: bg,
    fg: fg,
    cursor: l.cursor & 0xffffff,
    selection: l.selection & 0xffffff,
    palette: palette.length == 16 ? palette : themes['graphite']!.palette,
    // A theme made light has the accent as its cursor.
    accent: dark ? null : l.cursor & 0xffffff,
  );
  return (id: null, colours: colours, dark: dark);
}

const mono = TextStyle(
  fontFamily: 'GeistMono',
  fontFamilyFallback: ['Menlo', 'monospace'],
  fontSize: 12.5,
  height: 1.5,
);

/// The desktop's corners aren't circles but run into the sides.
ShapeBorder squircle(double r, {BorderSide side = BorderSide.none}) =>
    RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(r),
      side: side,
    );

/// A text field's frame, with the corners of everything else.
class _FieldBorder extends OutlineInputBorder {
  const _FieldBorder({super.borderSide})
    : super(borderRadius: const BorderRadius.all(Radius.circular(18)));

  RoundedSuperellipseBorder get _shape =>
      RoundedSuperellipseBorder(borderRadius: borderRadius, side: borderSide);
  @override
  _FieldBorder copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
    double? gapPadding,
  }) => _FieldBorder(borderSide: borderSide ?? this.borderSide);
  @override
  _FieldBorder scale(double t) => _FieldBorder(borderSide: borderSide.scale(t));
  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is _FieldBorder
      ? _FieldBorder(borderSide: BorderSide.lerp(a.borderSide, borderSide, t))
      : super.lerpFrom(a, t);
  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is _FieldBorder
      ? _FieldBorder(borderSide: BorderSide.lerp(borderSide, b.borderSide, t))
      : super.lerpTo(b, t);
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      _shape.getOuterPath(rect, textDirection: textDirection);
  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) => _shape.paint(canvas, rect, textDirection: textDirection);
}

/// What floats above the page: a hairline, and a shadow that is felt more than seen.
ShapeDecoration raised(Tones t, double r, {Color? color, double lift = 1}) =>
    ShapeDecoration(
      color: color ?? t.surface,
      shape: squircle(
        r,
        side: color == null || color.a == 0
            ? BorderSide(
                color: t.dark ? t.border.withValues(alpha: 0.8) : t.line,
                width: 0.8,
              )
            : BorderSide.none,
      ),
      shadows: [
        BoxShadow(
          color: Colors.black.withValues(alpha: (t.dark ? 0.3 : 0.07) * lift),
          blurRadius: 20 * lift,
          offset: Offset(0, 6 * lift),
        ),
      ],
    );

SystemUiOverlayStyle barStyle(Tones t) =>
    (t.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      systemNavigationBarIconBrightness: t.dark
          ? Brightness.light
          : Brightness.dark,
    );

ThemeData appTheme(Tones t) {
  final brightness = t.dark ? Brightness.dark : Brightness.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.accent,
    onPrimary: t.onAccent,
    secondary: t.accent,
    onSecondary: t.onAccent,
    secondaryContainer: t.active,
    onSecondaryContainer: t.text,
    surface: t.back,
    onSurface: t.text,
    onSurfaceVariant: t.muted,
    surfaceContainerLowest: t.back,
    surfaceContainerLow: t.surface,
    surfaceContainer: t.surface,
    surfaceContainerHigh: t.surface,
    surfaceContainerHighest: t.hover,
    outline: t.border,
    outlineVariant: t.line,
    error: t.bad,
    onError: t.onAccent,
    inverseSurface: t.text,
    onInverseSurface: t.back,
  );
  final base = ThemeData(
    colorScheme: scheme,
    brightness: brightness,
    fontFamily: 'Geist',
    scaffoldBackgroundColor: t.back,
    splashFactory: NoSplash.splashFactory,
    highlightColor: t.text.withValues(alpha: 0.05),
    extensions: [t],
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
  const label = TextStyle(
    fontFamily: 'Geist',
    fontSize: 15,
    fontWeight: FontWeight.w600,
  );
  final field = _FieldBorder(borderSide: BorderSide(color: t.border));
  return base.copyWith(
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.accent,
      selectionColor: t.accent.withValues(alpha: 0.3),
      selectionHandleColor: t.accent,
    ),
    dividerTheme: DividerThemeData(color: t.line, space: 1, thickness: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: t.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: t.border),
      ),
      titleTextStyle: TextStyle(
        fontFamily: 'Geist',
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: t.text,
      ),
      contentTextStyle: TextStyle(
        fontFamily: 'Geist',
        fontSize: 15,
        height: 1.45,
        color: t.muted,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.transparent,
      elevation: 0,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: Color.alphaBlend(t.text.withValues(alpha: 0.03), t.back),
      hintStyle: TextStyle(color: t.dim),
      floatingLabelBehavior: FloatingLabelBehavior.never,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(borderSide: BorderSide(color: t.accent)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: t.accent,
        shape: squircle(19) as OutlinedBorder,
        textStyle: label.copyWith(fontSize: 14.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: squircle(19) as OutlinedBorder,
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: squircle(19) as OutlinedBorder,
        side: BorderSide(color: t.border),
        foregroundColor: t.text,
        textStyle: label.copyWith(fontWeight: FontWeight.w500),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      thumbIcon: const WidgetStatePropertyAll(Icon(null)),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? t.accent
            : t.text.withValues(alpha: 0.13),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: t.accent,
      inactiveTrackColor: t.text.withValues(alpha: 0.1),
      thumbColor: Colors.white,
      overlayColor: Colors.transparent,
      trackHeight: 4,
      tickMarkShape: SliderTickMarkShape.noTickMark,
      showValueIndicator: ShowValueIndicator.never,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: t.accent,
      strokeCap: StrokeCap.round,
    ),
  );
}
