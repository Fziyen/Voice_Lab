import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

@JS('WebAssembly.Module')
extension type _Module._(JSObject _) implements JSObject {
  external factory _Module(JSUint8Array bytes);
}

@JS('WebAssembly.Instance')
extension type _Instance._(JSObject _) implements JSObject {
  external factory _Instance(_Module module, JSObject imports);
  external JSObject get exports;
}

@JS('WebAssembly.compile')
external JSPromise<_Module> _compile(JSUint8Array bytes);

@JS('Math')
external JSObject get _math;

@JS('BigInt')
external JSBigInt _bigInt(JSNumber value);

/// A 64-bit integer argument (JavaScript passes those as BigInt).
final class I64 {
  const I64(this.value);
  final int value;
}

/// One instance of a module built by wasm/build.sh. Its C functions take and
/// return 32-bit pointers into [buffer]; the memory may grow (and [buffer]
/// change) on any call that allocates.
class WasmModule {
  WasmModule._(this._exports);
  final JSObject _exports;

  static JSObject _imports() => JSObject()..['env'] = _math;

  /// Compiles off the main thread; use before the first [WasmModule.sync].
  static Future<WasmModule> load(String base64Module) async {
    final module = await _compile(base64Decode(base64Module).toJS).toDart;
    return WasmModule._(_Instance(module, _imports()).exports);
  }

  /// Compiles on the spot, for callers that cannot wait.
  factory WasmModule.sync(String base64Module) => WasmModule._(
    _Instance(_Module(base64Decode(base64Module).toJS), _imports()).exports,
  );

  ByteBuffer get buffer =>
      ((_exports['memory']! as JSObject)['buffer']! as JSArrayBuffer).toDart;

  ByteData bytes(int pointer, int length) =>
      ByteData.view(buffer, pointer, length);

  JSAny? _call(String name, List<Object> arguments) =>
      _exports.callMethodVarArgs(name.toJS, [
        for (final argument in arguments)
          switch (argument) {
            I64(:final value) => _bigInt(value.toJS),
            int() => argument.toJS,
            double() => argument.toJS,
            _ => throw ArgumentError.value(argument, 'argument'),
          },
      ]);

  /// Calls a function returning a C int (signed).
  int callInt(String name, [List<Object> arguments = const []]) =>
      (_call(name, arguments)! as JSNumber).toDartInt;

  /// Calls a function returning a pointer (unsigned).
  int callPointer(String name, [List<Object> arguments = const []]) =>
      callInt(name, arguments).toUnsigned(32);

  void callVoid(String name, [List<Object> arguments = const []]) =>
      _call(name, arguments);

  /// Zeroed memory, or throws when the heap cannot grow.
  int calloc(int size) {
    final pointer = callPointer('malloc', [size]);
    if (pointer == 0) throw StateError('Out of WebAssembly memory');
    Uint8List.view(buffer, pointer, size).fillRange(0, size, 0);
    return pointer;
  }

  void free(int pointer) => callVoid('free', [pointer]);

  /// A NUL-terminated C string.
  String string(int pointer) {
    final memory = Uint8List.view(buffer);
    var end = pointer;
    while (memory[end] != 0) {
      end++;
    }
    return utf8.decode(Uint8List.sublistView(memory, pointer, end));
  }
}

/// A signed 64-bit field, read as two 32-bit halves (dart2js has no
/// ByteData.getInt64).
int readInt64(ByteData data, int offset) =>
    data.getInt32(offset + 4, Endian.little) * 0x100000000 +
    data.getUint32(offset, Endian.little);
