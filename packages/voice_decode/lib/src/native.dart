// Bindings to src/voice_decode.h.
import 'dart:ffi';

import 'package:ffi/ffi.dart';

@Native<Int32 Function(Pointer<Utf8>, Pointer<Pointer<Void>>)>(
  symbol: 'vdec_open',
)
external int vdecOpen(Pointer<Utf8> path, Pointer<Pointer<Void>> out);

@Native<
  Int32 Function(
    Pointer<Void>,
    Pointer<Int32>,
    Pointer<Int32>,
    Pointer<Int64>,
    Pointer<Int32>,
  )
>(symbol: 'vdec_info', isLeaf: true)
external int vdecInfo(
  Pointer<Void> decoder,
  Pointer<Int32> rate,
  Pointer<Int32> channels,
  Pointer<Int64> frames,
  Pointer<Int32> codec,
);

@Native<Int32 Function(Pointer<Void>, Pointer<Int16>, Int32)>(
  symbol: 'vdec_read',
)
external int vdecRead(Pointer<Void> decoder, Pointer<Int16> pcm, int frames);

@Native<Void Function(Pointer<Void>)>(symbol: 'vdec_close')
external void vdecClose(Pointer<Void> decoder);
