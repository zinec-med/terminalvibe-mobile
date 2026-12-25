import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    await const FlutterRustBridgeNativeAssetsBuilder(
      cratePath: 'rust',
      // The app's own. Rust would take iOS 10 and the C parts today's, and the two don't link.
      extraCargoEnvironmentVariables: {'IPHONEOS_DEPLOYMENT_TARGET': '15.0'},
    ).run(input: input, output: output);
  });
}
