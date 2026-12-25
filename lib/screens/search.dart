import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../desk/options.dart';
import '../reach.dart';
import '../session.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'settings.dart';
import 'terminals.dart';
import 'threads.dart';

Future<void> openSearch(BuildContext context, Session s) => Navigator.push(
  context,
  PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 160),
    reverseTransitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (_, _, _) => _Search(session: s),
    transitionsBuilder: (_, a, _, child) =>
        FadeTransition(opacity: a, child: child),
  ),
);

/// Threads, what was said in them, and what can be done, by a few letters.
class _Search extends StatefulWidget {
  const _Search({required this.session});
  final Session session;
  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  final _text = TextEditingController();
  Timer? _soon;

  /// What the desktop found in the messages, for these words.
  List<Json> _said = const [];
  bool _looks = false;

  /// All the desktop can be told to do, once it was asked.
  List<Json> _commands = const [];

  Future<void> _ask() async {
    final far = widget.session.reach, q = _text.text.trim();
    _soon?.cancel();
    if (far == null || q.length < 2) {
      return setState(() {
        _said = const [];
        _looks = false;
      });
    }
    setState(() => _looks = true);
    _soon = Timer(const Duration(milliseconds: 250), () async {
      var l = const <Json>[];
      try {
        if (far.knows('threads:search')) {
          l = rows(await far.run('threads:search', [q]));
        }
        if (_commands.isEmpty) _commands = rows(await far.ask('commands'));
      } catch (_) {
        // The titles are searched here anyway.
      }
      if (!mounted || _text.text.trim() != q) return;
      setState(() {
        _said = l;
        _looks = false;
      });
    });
  }

  @override
  void dispose() {
    _soon?.cancel();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session, app = Scope.of(context), t = context.tones;
    final words = _text.text
        .toLowerCase()
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    bool fits(String text) => words.every(text.toLowerCase().contains);
    void away(VoidCallback f) {
      Navigator.pop(context);
      f();
    }

    final home = Navigator.of(context).context;
    final acts = <(IconData, String, VoidCallback)>[
      (LucideIcons.squarePen, 'New thread', app.openNew),
      (LucideIcons.squareTerminal, 'New terminal', () => newTerminal(home, s)),
      (
        LucideIcons.settings,
        'Settings',
        () => Navigator.push(
          home,
          MaterialPageRoute<void>(builder: (_) => SettingsScreen(session: s)),
        ),
      ),
      if (words.isNotEmpty)
        for (final c in _commands)
          (LucideIcons.monitor, '${c['name']}', () => runCommand(home, s, c)),
    ].where((a) => fits(a.$2)).toList();
    final hits = [
      for (final r in s.threads?.rows ?? const <ThreadRow>[])
        if (fits(
          '${r.title} ${r.folder} ${r.branch} ${r.model} ${r.workspace}',
        ))
          r,
    ];
    final said = [
      for (final v in _said)
        if (!hits.any((r) => r.id == v['id']))
          if (s.row('${v['id']}') case final r?) (r, '${v['snippet']}'),
    ];
    return Scaffold(
      appBar: TopBar(
        middle: TextField(
          controller: _text,
          autofocus: true,
          autocorrect: false,
          style: const TextStyle(fontSize: 17),
          onChanged: (_) => _ask(),
          decoration: const InputDecoration(
            hintText: 'Threads and actions',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        actions: [
          if (_text.text.isNotEmpty)
            IconBtn(
              LucideIcons.x,
              label: 'Clear',
              onTap: () {
                _text.clear();
                _ask();
              },
            ),
        ],
      ),
      body: hits.isEmpty && said.isEmpty && acts.isEmpty
          ? _looks
                ? const SizedBox()
                : Blank(
                    title: 'Nothing like that',
                    text: s.reach == null
                        ? 'Titles, folders, branches and models are searched.'
                        : 'Titles, messages, folders, branches and models are searched.',
                  )
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (hits.isNotEmpty) const SectionTitle('Threads'),
                for (final r in words.isEmpty ? hits.take(8) : hits)
                  ThreadTile(
                    session: s,
                    row: r,
                    onTap: () => away(() => app.openThread(r.id)),
                  ),
                if (said.isNotEmpty) const SectionTitle('In the messages'),
                for (final (r, text) in said)
                  ThreadTile(
                    session: s,
                    row: r,
                    found: text,
                    onTap: () => away(() => app.openThread(r.id)),
                  ),
                if (acts.isNotEmpty) const SectionTitle('Actions'),
                for (final (icon, label, f) in acts)
                  Tap(
                    scale: 0.985,
                    onTap: () => away(f),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 27,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          Icon(icon, size: 19, color: t.muted),
                          const SizedBox(width: 24),
                          Expanded(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
