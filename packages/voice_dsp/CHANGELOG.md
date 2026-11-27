## 0.0.3

* YIN includes complete low-frequency troughs and rejects extrapolated/out-of-range candidates without clamping.
* Evidence-based full-period check for a shallow dominant-second-harmonic dip; interpolated trough depths prevent high-frequency quantization from creating subharmonics.
* ABI v1, LPC, resampling and STFT remain unchanged. Extended synthetic regression covers 16/44.1/48 kHz, noise/harmonic/range/transition controls; human speech remains unvalidated.

## 0.0.2

* Additive LPC configuration and copied diagnostic ABI, preserving default result layout and algorithm settings.

## 0.0.1

* Stateful C ABI with explicit rate/frame metadata, copied spectra and quality flags.
* Streaming sinc resampling, YIN F0, Hann STFT and experimental LPC formant estimates.
* Native asset build hook, generated FFI bindings, deterministic signal and lifetime tests.
* No validated human-speech formant accuracy or baseline-quality claim; see repository validation docs.
