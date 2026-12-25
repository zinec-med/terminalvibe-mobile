import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:terminalvibe_mobile/theme.dart';
import 'package:terminalvibe_mobile/themes.dart';
import 'package:terminalvibe_mobile/widgets/markdown.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

Widget page(Widget child, {bool dark = true}) => MaterialApp(
  theme: appTheme(Tones.of(themes['graphite']!, dark: dark)),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  test('every theme can be read, by day and by night', () {
    for (final e in themes.entries) {
      for (final dark in [true, false]) {
        final t = Tones.of(e.value, dark: dark), at = '${e.key} dark: $dark';
        expect(t.back.computeLuminance() < 0.4, dark, reason: at);
        for (final ground in [t.back, t.surface, t.said]) {
          expect(contrast(t.text, ground), greaterThan(4.5), reason: at);
        }
        expect(contrast(t.muted, t.back), greaterThan(3), reason: at);
        expect(contrast(t.onAccent, t.accent), greaterThan(3), reason: at);
      }
    }
  });

  testWidgets('a reply shows its parts, and its files open', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(
      page(
        Markdown(
          '## Done\n\nSee `lib/main.dart`.\n\n- [x] one\n- [ ] two\n\n| A | B |\n| - | - |\n| 1 | 2 |\n\n```dart\nfinal a = 1;\n```',
          onFile: opened.add,
        ),
      ),
    );
    expect(find.text('Done', findRichText: true), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);
    expect(find.textContaining('final a', findRichText: true), findsOneWidget);
    await tester.tapOnText(find.textRange.ofSubstring('lib/main.dart'));
    expect(opened, ['lib/main.dart']);
  });

  testWidgets('a reply that is still being written has no loose ends', (
    tester,
  ) async {
    const whole =
        '**Bold** and `code`\n\n```ts\nlet a = [1, 2]\n```\n\n| A | B |\n| - | - |\n| 1 | 2 |\n\n1. one\n   - two\n\n> said [so](https://x.y)';
    for (var i = 0; i <= whole.length; i++) {
      await tester.pumpWidget(page(Markdown(whole.substring(0, i))));
      expect(tester.takeException(), isNull, reason: 'after $i characters');
    }
  });
}
