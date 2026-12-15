/// Voice Lab's DSP engine (src/voice_dsp.c). Native platforms call the C code
/// through FFI; browsers run the same C code compiled to WebAssembly.
library;

export 'src/frames.dart';
export 'src/native_dsp_ffi.dart'
    if (dart.library.js_interop) 'src/web/native_dsp_web.dart';
