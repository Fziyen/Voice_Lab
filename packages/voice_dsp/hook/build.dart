import 'package:native_toolchain_c/native_toolchain_c.dart';
import 'package:logging/logging.dart';
import 'package:hooks/hooks.dart';
import 'package:code_assets/code_assets.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    final packageName = input.packageName;
    final cbuilder = CBuilder.library(
      name: packageName,
      assetName: '${packageName}_bindings_generated.dart',
      sources: ['src/$packageName.c'],
      std: 'c11',
      libraries:
          input.config.code.targetOS == OS.android ||
              input.config.code.targetOS == OS.linux
          ? ['m']
          : [],
    );
    await cbuilder.run(
      input: input,
      output: output,
      logger: Logger('')
        ..level = .ALL
        // Build-hook diagnostics go to the compiler log.
        // ignore: avoid_print
        ..onRecord.listen((record) => print(record.message)),
    );
  });
}
