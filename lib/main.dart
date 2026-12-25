import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'notify.dart';
import 'src/rust/frb_generated.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Geist',
    ], await rootBundle.loadString('assets/fonts/LICENSE.txt'));
  });
  await RustLib.init();
  final support = await getApplicationSupportDirectory();
  final store = Store(SystemVault(), cacheDir: '${support.path}/desktops');
  await store.load();
  runApp(App(store: store, notifier: Notifier()));
}
