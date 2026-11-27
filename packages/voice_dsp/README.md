# voice_dsp

C11, offline Voice Lab DSP package generated with Flutter's `package_ffi` template and native-asset build hooks. Independent of Flutter widgets and microphone APIs. ABI and ownership: [`src/voice_dsp.h`](src/voice_dsp.h). Algorithms, gates, results and scientific limitations: [`../../docs/dsp-validation.md`](../../docs/dsp-validation.md).

```sh
flutter pub get # resolves the generated Flutter example as well
dart run ffigen --config ffigen.yaml
dart test
dart run tool/benchmark.dart
```

From the repository root: `./tool/test_native.sh` builds the standalone C tests with sanitizers. `NativeDsp` is synchronous: call it from a worker isolate; it must be disposed on that owning isolate. Formants are experimental and nullable. No third-party DSP library, raw audio storage or C++ standard-library packaging is required.

## Explicit offline export

`dart run tool/analyze_wav.dart --input /path/input.wav --output /path/new-output --ceiling 5000 --spectrum` analyzes PCM16 RIFF/WAVE using the same C engine, preserves every complete 20 ms hop, writes nullable CSV values/optional STFT bins and a settings/hash manifest. No microphone access or raw audio copy. Use Flutter's bundled Dart consistently if another Dart SDK is installed. Bounded reader/export API: `lib/offline_analysis.dart`; complete instructions and measured Praat limitations: [offline analysis](../../docs/offline-analysis.md).

Tests: `dart test` includes PCM metadata/channel normalization, malformed/truncated files, every-hop timestamps and signal suppression, optional spectrum output, empty files, native allocation lifetimes and concurrent export protection. Synthetic reference comparisons do not validate human formants or enable baseline saving.

Version 0.0.2 adds `vd_create_config`/`NativeDsp(lpcOrder:, lpcWindowMs:)` and copied `vd_copy_diagnostics`/`NativeDsp.diagnostics`, preserving the ABI v1 result layout, legacy `vd_create` defaults and pitch/STFT configuration. Order 0 is automatic, otherwise even 6–18; LPC support is 20–50 ms. Caller/native buffers remain fixed and owner-thread-only; reset clears diagnostics, dispose releases the reusable Dart diagnostic allocation. Fits/envelopes are diagnostic data, not valid formants unless the normal selector accepts them. No borrowed pointers or roots cross FFI. CLI `--diagnostics` exports actual counted arrays/reasons; `--lpc-order` and `--lpc-window-ms` expose reversible research controls. Tests also verify copied diagnostic lifetime, invalid configuration, silence clearing, and half-sample short-window centres. See the header and offline docs for units/ownership.

## 0.0.3 acoustic regression

YIN now checks complete edge troughs and interpolated full-period evidence for
weak fundamentals. C ABI v1, LPC, STFT and resampling settings are unchanged.
Nominal pitch65–600 Hz has a64.5–601 Hz interpolation guard; no boundary clamping.
[Current quantified regressions](../../docs/ACOUSTIC_VALIDATION.md) and
[remaining formant failures](../../docs/FORMANT_VALIDATION.md) distinguish synthetic
checks from human validation. Developer batch adapter `tool/analyze_synthetic_suite.dart`
accepts explicitly synthetic manifests/NEW outputs and reuses the existing WAV
engine; it is never a microphone/demo source. Run `../../tool/check.sh --acoustic`
from the root with the same Flutter-bundled Dart; no microphone or human input.


## 0.0.4 experimental phonation

Additive `vd_copy_phonation`/`NativeDsp.phonation` and `AnalysisFrame.phonation`
carry nullable uncorrected H1–H2, harmonic spectral slope and an unsmoothed CPP
variant with the original centre timestamp. Legacy result/diagnostic C layouts
and YIN/LPC/STFT defaults remain unchanged. Owner allocation/copy/reset/destroy
contract matches diagnostics; no native process allocation or borrowed pointers.
Signal/voicing/contrast gates are engineering rules, not calibrated confidence.
No corrected harmonics, HNR, perceptual weight or gender score. Mathematical and
Praat method comparisons, parameters, known disagreements and current platform
limits: [phonation report](../../docs/VOCAL_WEIGHT_ANALYSIS.md). Package/native tests
include missing harmonics, copied lifetimes, gain invariance and suppression.
