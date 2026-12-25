import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../session.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// `http://localhost:5173/x` of the desktop, as the phone finds it: the desktop's address in the network.
String fromHere(String url, String desktop) {
  final u = Uri.tryParse(url), d = Uri.tryParse(desktop);
  const here = {'localhost', '127.0.0.1', '0.0.0.0', '::1', '[::1]', '::'};
  return u == null || d == null || d.host.isEmpty || !here.contains(u.host)
      ? url
      : u.replace(host: d.host).toString();
}

/// Asks which port or address, then shows it.
Future<void> askPreview(BuildContext context, Session s) async {
  final a = await askText(
    context,
    title: 'Preview an app',
    hint: 'Port or address, e.g. 5173',
    action: 'Open',
  );
  if (a == null || !context.mounted) return;
  final url = RegExp(r'^:?\d+$').hasMatch(a)
      ? 'http://localhost:${a.replaceFirst(':', '')}'
      : a.contains('://')
      ? a
      : 'http://$a';
  await openPreview(context, s, url);
}

Future<void> openPreview(BuildContext context, Session s, String url) async {
  final u = fromHere(url, s.status.address);
  if (WebViewPlatform.instance == null) return openUrl(context, u);
  await Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => PreviewScreen(url: u)),
  );
}

/// What an agent builds, running on the desktop, looked at from the phone.
class PreviewScreen extends StatefulWidget {
  const PreviewScreen({super.key, required this.url});
  final String url;
  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  late final WebViewController _web;
  late String _at = widget.url;
  String? _error;
  int _done = 0;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) => _set(() => _done = p),
          onPageStarted: (u) => _set(() {
            _at = u;
            _error = null;
          }),
          onUrlChange: (c) => _set(() => _at = c.url ?? _at),
          onWebResourceError: (e) {
            if (e.isForMainFrame ?? false) {
              _set(() => _error = e.description);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  void _set(VoidCallback f) {
    if (mounted) setState(f);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tones, u = Uri.tryParse(_at);
    return Scaffold(
      appBar: TopBar(
        middle: Tap(
          onTap: () async {
            final a = await askText(
              context,
              title: 'Address',
              value: _at,
              action: 'Open',
            );
            if (a != null) {
              await _web.loadRequest(
                Uri.parse(a.contains('://') ? a : 'http://$a'),
              );
            }
          },
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.centerLeft,
            decoration: ShapeDecoration(
              color: t.surface,
              shape: squircle(17) as OutlinedBorder,
            ),
            child: Text(
              u == null || u.host.isEmpty
                  ? _at
                  : '${u.host}${u.hasPort ? ':${u.port}' : ''}${u.path == '/' ? '' : u.path}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14.5, color: t.muted),
            ),
          ),
        ),
        actions: [
          IconBtn(
            LucideIcons.rotateCw,
            label: 'Reload',
            size: 18,
            onTap: () => _web.reload(),
          ),
          IconBtn(
            LucideIcons.ellipsis,
            label: 'More',
            onTap: () => showActions(context, 'Preview', [
              (
                LucideIcons.chevronLeft,
                'Back a page',
                () async {
                  if (await _web.canGoBack()) await _web.goBack();
                },
              ),
              (
                LucideIcons.externalLink,
                'Open in the browser',
                () => openUrl(context, _at),
              ),
              (LucideIcons.copy, 'Copy address', () => copy(context, _at)),
            ]),
          ),
        ],
      ),
      body: _error != null
          ? Blank(
              icon: LucideIcons.globe,
              title: 'The page didn’t open',
              text: 'A dev server often listens to its own computer only. Start it so that the network may reach it, for example with --host 0.0.0.0.',
              action: OutlinedButton(
                onPressed: () {
                  setState(() => _error = null);
                  _web.reload();
                },
                child: const Text('Try again'),
              ),
            )
          : Column(
              children: [
                SizedBox(
                  height: 2,
                  child: _done < 100
                      ? LinearProgressIndicator(
                          value: _done / 100,
                          backgroundColor: Colors.transparent,
                        )
                      : null,
                ),
                Expanded(child: WebViewWidget(controller: _web)),
              ],
            ),
    );
  }
}
