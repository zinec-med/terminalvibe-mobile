import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../app.dart';
import '../src/rust/api/pairing.dart';
import '../src/rust/api/types.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Greets the desktop behind an invitation, and keeps it. False: it couldn't be reached; the user knows why.
Future<bool> pairWith(BuildContext context, Invite invite) async {
  final app = Scope.of(context), nav = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(
        children: [
          Pulse(size: 20),
          SizedBox(width: 18),
          Text('Looking for the desktop…'),
        ],
      ),
    ),
  );
  try {
    final name = await greet(invite: invite);
    nav.pop();
    app.store.add(invite, name);
    nav.popUntil((r) => r.isFirst);
    return true;
  } on LinkError catch (e) {
    nav.pop();
    if (!nav.context.mounted) return false;
    final (title, text) = e.kind == FailKind.unpaired
        ? (
            'The key isn’t right',
            'The desktop answered, but it has another key now. Take the code that Settings, Phone app shows at this moment.',
          )
        : (
            'Can’t reach the desktop',
            'Is TerminalVibe open there, and are both on the same network? A guest network often keeps devices apart. On Windows, Settings, Phone app can open the firewall.',
          );
    if (!nav.mounted) return false;
    await showDialog<void>(
      context: nav.context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return false;
  }
}

class PairScreen extends StatelessWidget {
  const PairScreen({super.key, this.first = false});

  /// Nothing is paired yet: this is all there is to the app.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final t = context.tones;
    return Scaffold(
      appBar: first ? null : const TopBar(title: 'Add a desktop'),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (first) ...[
                              const SizedBox(height: 28),
                              Image.asset(
                                'assets/brand/mark.png',
                                width: 58,
                                color: t.accent,
                                filterQuality: FilterQuality.medium,
                              ),
                              const SizedBox(height: 30),
                              const Text(
                                'Your agents,\nwherever you are',
                                style: TextStyle(
                                  fontSize: 36,
                                  height: 1.12,
                                  letterSpacing: -1.1,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'Follow their work, answer their questions and open your terminals, straight from your own computer.',
                                style: TextStyle(
                                  fontSize: 16.5,
                                  height: 1.45,
                                  color: t.muted,
                                ),
                              ),
                              const SizedBox(height: 34),
                            ],
                            Group(
                              margin: EdgeInsets.zero,
                              children: [
                                for (final (icon, title, text) in const [
                                  (
                                    LucideIcons.monitor,
                                    'Open TerminalVibe on your computer',
                                    'Both on the same network',
                                  ),
                                  (
                                    LucideIcons.settings,
                                    'Go to Settings, Phone app',
                                    'Turn it on, and it shows a code',
                                  ),
                                  (
                                    LucideIcons.qrCode,
                                    'Scan the code',
                                    'That’s all: no account',
                                  ),
                                ])
                                  Line(
                                    icon: icon,
                                    title: title,
                                    subtitle: text,
                                    trailing: const SizedBox(),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 32),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              FilledButton.icon(
                                icon: const Icon(
                                  LucideIcons.scanLine,
                                  size: 19,
                                ),
                                label: const Text('Scan the code'),
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) => const ScanScreen(),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(64, 48),
                                  foregroundColor: t.muted,
                                ),
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) => const TypeScreen(),
                                  ),
                                ),
                                child: const Text('Type the address instead'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _camera = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.normal,
  );
  bool _busy = false;
  String _hint = 'Point the camera at the code in Settings, Phone app';

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  Future<void> _found(BarcodeCapture c) async {
    final code = c.barcodes.map((b) => b.rawValue).nonNulls.firstOrNull;
    if (_busy || code == null) return;
    final Invite invite;
    try {
      invite = readCode(code: code);
    } on LinkError catch (e) {
      if (_hint != e.message) setState(() => _hint = e.message);
      return;
    }
    _busy = true;
    final ok = await pairWith(context, invite);
    if (!ok && mounted) _busy = false;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    extendBodyBehindAppBar: true,
    appBar: AppBar(
      backgroundColor: Colors.transparent,
      foregroundColor: Colors.white,
    ),
    body: Stack(
      fit: StackFit.expand,
      children: [
        MobileScanner(
          controller: _camera,
          onDetect: _found,
          errorBuilder: (context, e) => Blank(
            icon: LucideIcons.cameraOff,
            title: e.errorCode == MobileScannerErrorCode.permissionDenied
                ? 'The camera isn’t allowed'
                : 'The camera can’t be used',
            text: e.errorCode == MobileScannerErrorCode.permissionDenied
                ? 'Allow it in the phone’s settings, or type the address instead.'
                : 'You can type the address instead.',
            action: OutlinedButton(
              onPressed: () => Navigator.pushReplacement(
                context,
                MaterialPageRoute<void>(builder: (_) => const TypeScreen()),
              ),
              child: const Text('Type the address'),
            ),
          ),
        ),
        IgnorePointer(
          child: Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: ShapeDecoration(
                shape: squircle(
                  44,
                  side: const BorderSide(color: Colors.white, width: 3),
                ),
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            child: Container(
              margin: const EdgeInsets.all(24),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _hint,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class TypeScreen extends StatefulWidget {
  const TypeScreen({super.key});
  @override
  State<TypeScreen> createState() => _TypeScreenState();
}

class _TypeScreenState extends State<TypeScreen> {
  final _address = TextEditingController(), _key = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final Invite invite;
    try {
      // The whole link may have been pasted.
      final link = [
        _address.text,
        _key.text,
      ].map((t) => t.trim()).where((t) => t.startsWith('terminalvibe://'));
      invite = link.isNotEmpty
          ? readCode(code: link.first)
          : readTyped(address: _address.text, key: _key.text);
    } on LinkError catch (e) {
      return setState(() => _error = e.message);
    }
    setState(() => _error = null);
    await pairWith(context, invite);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const TopBar(title: 'Type the address'),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Both are beside the code in the desktop’s Settings, Phone app.',
            style: TextStyle(fontSize: 15, color: context.tones.muted),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _address,
            autofocus: true,
            autocorrect: false,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Address',
              hintText: '192.168.1.10:7690',
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _key,
            autocorrect: false,
            enableSuggestions: false,
            style: mono.copyWith(fontSize: 15),
            onSubmitted: (_) => _go(),
            decoration: const InputDecoration(
              labelText: 'Key',
              hintText: '24 letters and digits',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!, style: TextStyle(color: context.tones.bad)),
          ],
          const SizedBox(height: 24),
          FilledButton(onPressed: _go, child: const Text('Pair')),
        ],
      ),
    ),
  );
}
