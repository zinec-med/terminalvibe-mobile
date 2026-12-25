import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide Step;
import 'package:flutter_test/flutter_test.dart';
import 'package:terminalvibe_mobile/src/rust/api/pairing.dart';
import 'package:terminalvibe_mobile/src/rust/api/types.dart';
import 'package:terminalvibe_mobile/store.dart';
import 'package:terminalvibe_mobile/theme.dart';
import 'package:terminalvibe_mobile/themes.dart';
import 'package:terminalvibe_mobile/voice.dart';
import 'package:terminalvibe_mobile/widgets/code.dart';
import 'package:terminalvibe_mobile/widgets/common.dart';
import 'package:terminalvibe_mobile/widgets/markdown.dart';
import 'package:terminalvibe_mobile/widgets/steps.dart';

Step step(
  StepKind kind, {
  String summary = '',
  List<String> files = const [],
}) => Step(
  kind: kind,
  name: '',
  summary: summary,
  detail: '',
  output: '',
  failed: false,
  running: false,
  files: [
    for (final f in files) FileChange(path: f, added: 1, removed: 0, patch: ''),
  ],
);

void main() {
  test('every agent the desktop knows has its logo', () {
    // Its own, and those of the ACP Registry.
    const all =
        'claude codex gemini antigravity opencode cursor-agent copilot amp qwen aider zcode '
        'amp-acp antigravity-acp auggie autohand bob claude-acp cline codebuddy-code codex-acp cortex-code '
        'corust-agent crow-cli cursor deepagents devin dimcode dirac factory-droid fast-agent github-copilot-cli '
        'gitlab-duo glm-acp-agent goose grok-build harn junie kilo kimchi kimi kimi-code kiro minimax-code '
        'minion-code mistral-vibe muse-code nova opencode-v2 pi-acp poolside qoder qwen-code sigit stakpak vtcode';
    for (final n in all.split(' ')) {
      final f = File('assets/agents/${AgentIcon.logo(n)}.png');
      expect(f.existsSync(), isTrue, reason: n);
    }
  });
  test('a thread without a project isn’t called by its number', () {
    expect(
      projectName(r'C:\Users\me\.terminalvibe\scratch\7814f66c-8634'),
      noProject,
    );
    expect(projectName('/home/me/.terminalvibe/scratch/7814f66c/'), noProject);
    expect(projectName('/home/me/scratch/app'), 'app');
  });
  test('what in a reply opens as a file', () {
    for (final s in ['lib/main.dart', 'main.rs', 'src/a.ts:12', 'README.md']) {
      expect(looksLikeFile(s), isTrue, reason: s);
    }
    for (final s in ['npm test', 'refresh()', '1.2.3', 'example.com', 'x']) {
      expect(looksLikeFile(s), isFalse, reason: s);
    }
  });

  test('what is read aloud has no signs in it', () {
    expect(
      spoken(
        '## Done\n\n**All** of `a.ts` is in [the notes](https://x.y/z).\n\n```ts\nlet a = 1\n```\n- one',
      ),
      'Done\nAll of a.ts is in the notes.\n (code) \none',
    );
    expect(spoken('| A | B |\n| --- | --- |\n| 1 | 2 |'), isNot(contains('-')));
  });

  test('steps in words', () {
    expect(did([step(StepKind.command)]), 'Ran a command');
    expect(
      did([
        step(StepKind.edit, files: ['a']),
        step(StepKind.edit, files: ['a']),
        step(StepKind.edit, files: ['b']),
        step(StepKind.read),
      ]),
      'Edited 2 files, read a file',
    );
  });

  test('the desktop’s theme is found by its colours', () {
    TermLook look(int bg, int fg) => TermLook(
      background: 0xff000000 | bg,
      foreground: 0xff000000 | fg,
      cursor: 0xffffffff,
      selection: 0xff333333,
      palette: Uint32List.fromList(List.filled(16, 0xff808080)),
      cursorStyle: 'bar',
      cursorBlink: true,
    );
    for (final e in themes.entries) {
      expect(desktopTheme(look(e.value.bg, e.value.fg)).id, e.key);
    }
    final own = desktopTheme(look(0xfafafa, 0x111111));
    expect(own.id, isNull);
    expect(own.dark, isFalse);
  });

  test('code is coloured without losing any of it', () {
    const code = 'export async function f() { // go\n  return "a" + 12\n}';
    final span = colored(
      Tones.of(themes['graphite']!, dark: true),
      code,
      languageOf('a.ts'),
      const TextStyle(),
    );
    expect(span.toPlainText(), code);
  });

  test('what is stored comes back', () async {
    final vault = MemoryVault();
    final a = Store(vault, cacheDir: '');
    a.add(const Invite(urls: ['http://10.0.0.2:7690'], token: 't'), 'studio');
    a.setTheme('graphite');
    a.setDark(false);
    a.setLock(true);
    await pumpEventQueue();
    final b = Store(vault, cacheDir: '');
    await b.load();
    expect(b.active?.name, 'studio');
    expect(b.active?.token, 't');
    expect((b.theme, b.dark, b.lock), ('graphite', false, true));
  });
}
