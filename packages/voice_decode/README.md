# voice_decode

Decodes compressed audio files to interleaved 16-bit PCM for Voice Lab's
import, using the decoders that come with the system, so nothing is bundled
and no codec licences are needed:

| Platform | Decoder | Reads |
|---|---|---|
| iOS, macOS | AudioToolbox `ExtAudioFile` | M4A (AAC, HE-AAC, ALAC), MP3, AAC (ADTS), CAF, AIFF, FLAC |
| Android | NDK `AMediaExtractor` + `AMediaCodec` | M4A (AAC, HE-AAC), MP3, AAC (ADTS), FLAC, Ogg/Opus, AMR/3GP. Apple Lossless only where the phone has a decoder (stock Android has none): `VDEC_ERR_UNSUPPORTED` otherwise. |
| Windows, Linux | none yet | `vdec_open` returns `VDEC_ERR_UNSUPPORTED` |
| Browsers | none yet | `AudioDecoder.available` is false and `open` throws `DecodeError.unsupported` |

The C interface is in [`src/voice_decode.h`](src/voice_decode.h); the build
hook compiles the matching source for the target. Decoding is synchronous, so
it belongs on a worker isolate.

```dart
final decoder = AudioDecoder.open(path); // rate, channels, framesEstimate, codec
final block = Int16List(8192 * decoder.channels);
try {
  for (var n = decoder.read(block); n > 0; n = decoder.read(block)) {
    // block[0 .. n * channels) holds the next n frames.
  }
} finally {
  decoder.close();
}
```

HE-AAC is decoded at its full rate (with spectral band replication), not the
base layer's.
