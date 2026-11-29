import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Compiles the vendored, unmodified Monocypher 4.0.2 for every target.
void main(List<String> args) async {
  await build(args, (input, output) async {
    await CBuilder.library(
      name: input.packageName,
      assetName: 'src/native.dart',
      sources: ['src/monocypher.c'],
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
