# voice_dsp

C11, offline Voice Lab DSP package generated with Flutter's `package_ffi` template and native-asset build hooks. Independent of Flutter widgets and microphone APIs. ABI and ownership: [`src/voice_dsp.h`](src/voice_dsp.h). Validation on human speech: [`../../docs/FORMANT_VALIDATION.md`](../../docs/FORMANT_VALIDATION.md).

```sh
flutter pub get
dart run ffigen --config ffigen.yaml
```

`NativeDsp` is synchronous: call it from a worker isolate; it must be disposed on that owning isolate. Formants are experimental and nullable. No third-party DSP library, raw audio storage or C++ standard-library packaging is required.

In a browser, `NativeDsp` runs the same C code compiled to WebAssembly, with the same API and results. Call `initVoiceDsp()` once at startup, and rebuild the module with [`wasm/build.sh`](../../wasm/build.sh) after changing any C file.

## Explicit offline export

`lib/offline_analysis.dart` analyzes PCM16 RIFF/WAVE using the same C engine, preserves every complete 20 ms hop, writes nullable CSV values/optional STFT bins and a settings/hash manifest. No microphone access or raw audio copy.

Synthetic reference comparisons do not validate human formants or enable baseline saving.

Version 0.0.2 adds `vd_create_config`/`NativeDsp(lpcOrder:, lpcWindowMs:)` and copied `vd_copy_diagnostics`/`NativeDsp.diagnostics`, preserving the ABI v1 result layout, legacy `vd_create` defaults and pitch/STFT configuration. Order 0 is automatic, otherwise even 6–18; LPC support is 20–50 ms. Caller/native buffers remain fixed and owner-thread-only; reset clears diagnostics, dispose releases the reusable Dart diagnostic allocation. Fits/envelopes are diagnostic data, not valid formants unless the normal selector accepts them. No borrowed pointers or roots cross FFI. See the header and offline docs for units/ownership.

## 0.0.3 acoustic regression

YIN now checks complete edge troughs and interpolated full-period evidence for
weak fundamentals. C ABI v1, LPC, STFT and resampling settings are unchanged.
Nominal pitch65–600 Hz has a64.5–601 Hz interpolation guard; no boundary clamping.
[Human-speech validation](../../docs/FORMANT_VALIDATION.md) is kept separate
from the synthetic checks.

## 0.0.4 experimental phonation

Additive `vd_copy_phonation`/`NativeDsp.phonation` and `AnalysisFrame.phonation`
carry nullable uncorrected H1–H2, harmonic spectral slope and an unsmoothed CPP
variant with the original centre timestamp. Legacy result/diagnostic C layouts
and YIN/LPC/STFT defaults remain unchanged. Owner allocation/copy/reset/destroy
contract matches diagnostics; no native process allocation or borrowed pointers.
Signal/voicing/contrast gates are engineering rules, not calibrated confidence.
No corrected harmonics, HNR, perceptual weight or gender score. Package/native tests
include missing harmonics, copied lifetimes, gain invariance and suppression.
