import 'package:voice_io/wasm.dart';

import 'module.g.dart';

WasmModule? _module;

/// Compiles the WebAssembly Monocypher. Call once before the first use;
/// without it the first use compiles it synchronously.
Future<void> initVoiceVault() async {
  _module ??= await WasmModule.load(wasmModuleBase64);
}

WasmModule get vaultModule => _module ??= WasmModule.sync(wasmModuleBase64);
