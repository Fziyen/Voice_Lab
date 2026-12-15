// The part of dart:isolate Voice Lab uses, for browsers, which have no Dart
// isolates: the work runs on the page's own thread, a turn of the event loop
// later, and ports deliver messages asynchronously as they do natively.
import 'dart:async';
import 'dart:typed_data';

class Isolate {
  Isolate._();

  static const immediate = 0;
  static const beforeNextEvent = 1;

  /// Runs [computation] and returns its result (or error).
  static Future<R> run<R>(
    FutureOr<R> Function() computation, {
    String? debugName,
  }) async {
    // Let the caller's frame finish first, as a real isolate would.
    await Future<void>.delayed(Duration.zero);
    return await computation();
  }

  /// Starts [entryPoint] with [message] after the current event.
  static Future<Isolate> spawn<T>(
    void Function(T message) entryPoint,
    T message, {
    bool paused = false,
    bool errorsAreFatal = true,
    SendPort? onExit,
    SendPort? onError,
    String? debugName,
  }) async {
    final isolate = Isolate._();
    Timer.run(() {
      if (!isolate._killed) entryPoint(message);
    });
    return isolate;
  }

  bool _killed = false;

  void kill({int priority = beforeNextEvent}) {
    _killed = true;
  }
}

class SendPort {
  SendPort._(this._port);
  final ReceivePort _port;

  void send(Object? message) {
    final port = _port;
    scheduleMicrotask(() {
      if (!port._controller.isClosed) port._controller.add(message);
    });
  }
}

class ReceivePort extends Stream<dynamic> {
  ReceivePort([String debugName = '']);

  final _controller = StreamController<dynamic>();
  late final SendPort sendPort = SendPort._(this);

  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _controller.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  void close() {
    unawaited(_controller.close());
  }
}

/// Bytes handed to "another isolate". Natively this avoids a copy; here the
/// bytes are copied once so the sender may reuse its buffers, as natively.
class TransferableTypedData {
  TransferableTypedData._(this._bytes);

  factory TransferableTypedData.fromList(List<TypedData> list) {
    final builder = BytesBuilder();
    for (final data in list) {
      builder.add(
        Uint8List.view(data.buffer, data.offsetInBytes, data.lengthInBytes),
      );
    }
    // An exact-size buffer: the receiver reads the whole of it.
    return TransferableTypedData._(Uint8List.fromList(builder.takeBytes()));
  }

  Uint8List? _bytes;

  ByteBuffer materialize() {
    final bytes = _bytes;
    if (bytes == null) {
      throw ArgumentError('Already materialized');
    }
    _bytes = null;
    return bytes.buffer;
  }
}
