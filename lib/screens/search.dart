import 'package:material_ui/material_ui.dart';

import '../app.dart';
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

/// Threads, and what can be done, by a few letters.
class _Search extends StatefulWidget {
  const _Search({required this.session});
  final Session session;
  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  final _text = TextEditingController();
  @override
  void dispose() {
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
    ].where((a) => fits(a.$2)).toList();
    final rows = [
      for (final r in s.threads?.rows ?? const <ThreadRow>[])
        if (fits(
          '${r.title} ${r.folder} ${r.branch} ${r.model} ${r.workspace}',
        ))
          r,
    ];
    return Scaffold(
      appBar: TopBar(
        middle: TextField(
          controller: _text,
          autofocus: true,
          autocorrect: false,
          style: const TextStyle(fontSize: 17),
          onChanged: (_) => setState(() {}),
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
              onTap: () => setState(_text.clear),
            ),
        ],
      ),
      body: rows.isEmpty && acts.isEmpty
          ? const Blank(
              icon: LucideIcons.searchX,
              title: 'Nothing like that',
              text: 'Titles, folders, branches and models are searched.',
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (rows.isNotEmpty) const SectionTitle('Threads'),
                for (final r in words.isEmpty ? rows.take(8) : rows)
                  ThreadTile(
                    row: r,
                    onTap: () => away(() => app.openThread(r.id)),
                  ),
                if (acts.isNotEmpty) const SectionTitle('Actions'),
                for (final (icon, label, f) in acts)
                  Tap(
                    scale: 0.985,
                    onTap: () => away(f),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 23,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          Icon(icon, size: 19, color: t.muted),
                          const SizedBox(width: 19),
                          Text(
                            label,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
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
