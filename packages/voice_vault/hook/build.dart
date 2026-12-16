import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Compiles the vendored, unmodified Monocypher 4.0.2 for every target, plus
/// the Windows export list in src/exports.c and the passphrase wrapper in
/// src/vault_kdf.c.
void main(List<String> args) async {
  await build(args, (input, output) async {
    // Browsers run the WebAssembly build of the same C code (wasm/build.sh),
    // so the web build compiles nothing here.
    if (!input.config.buildCodeAssets) return;
    await CBuilder.library(
      name: input.packageName,
      assetName: 'src/native.dart',
      sources: ['src/monocypher.c', 'src/exports.c', 'src/vault_kdf.c'],
      std: 'c99',
    ).run(
      input: input,
      output: output,
      logger: Logger('')
        ..level = Level.WARNING
        // Build-hook diagnostics go to the compiler log.
        // ignore: avoid_print
        ..onRecord.listen((record) => print(record.message)),
    );
  });
}
