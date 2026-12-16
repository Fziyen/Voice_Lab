/// Decodes compressed audio files to 16-bit PCM with the system's own
/// decoders: AudioToolbox on iOS and macOS, MediaCodec on Android. Windows
/// and Linux have no decoder yet ([AudioDecoder.available] is false).
library;

export 'src/decoder_ffi.dart'
    if (dart.library.js_interop) 'src/decoder_web.dart';
export 'src/errors.dart';
