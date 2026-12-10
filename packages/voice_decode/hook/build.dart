import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Compiles the decoder for the target: AudioToolbox on iOS and macOS, NDK
/// MediaCodec on Android, and a stub that refuses every file elsewhere.
void main(List<String> args) async {
  await build(args, (input, output) async {
    final os = input.config.code.targetOS;
    final apple = os == OS.iOS || os == OS.macOS;
    await CBuilder.library(
      name: input.packageName,
      assetName: 'src/native.dart',
      sources: [
        apple
            ? 'src/decode_apple.c'
            : os == OS.android
            ? 'src/decode_android.c'
            : 'src/decode_stub.c',
      ],
      std: 'c11',
      // The builder adds `frameworks` only for Objective-C sources.
      frameworks: const [],
      flags: apple
          ? const ['-framework', 'AudioToolbox', '-framework', 'CoreFoundation']
          : const [],
      libraries: os == OS.android ? const ['mediandk', 'm'] : const [],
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
