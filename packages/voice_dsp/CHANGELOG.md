## 0.1.3

* Formants come from weighted linear prediction: a covariance LPC fit in which each sample's error counts in proportion to the energy of the previous millisecond, so the closed-glottis part of each pitch period dominates and harmonics pull the poles less. The autocorrelation fit still gates frames (energy, stability, residual). Poles outside the unit circle are reflected inside.
* Resonances up to 700 Hz wide are accepted (was 500 Hz).
* The resampler's filter spans 1 ms either side of each output sample at every input rate (Kaiser window, cutoff at the analysis Nyquist), flat to 4.5 kHz. The old 96-tap Blackman filter was −1.5 dB at 4 kHz and −6 dB at 4.5 kHz.
* Synthetic voices with known formants: F1 error 3.1% → 1.6%, typical reading error 0.042 → 0.023 across 100–300 Hz. Hillenbrand corpus: F3 gross errors 4.8% → 1.5%, readings in 20 dB noise within ±0.015 of clean (was ±0.024). Pitch unchanged. See docs/FORMANT_VALIDATION.md.
* ABI v1 unchanged.

## 0.1.2

* The noise gate's background level comes only from silence and from frames at least 40 ms away from voice on both sides, so pitch dropouts inside a voice no longer become its own noise floor.

## 0.1.1

* Octave-up guard in YIN: when a fraction of the real period passes the threshold first (strong harmonics, common in close vowels), a clearly deeper trough at 2–4× that lag is used. Gross pitch errors (> 20%) on the Hillenbrand corpus: 39 → 13 of 1,520 readings.
* Background-noise floor (follows quiet frames, creeps up 0.5 dB/s). Formants need the frame at least 15 dB above it; otherwise the new `VD_NOISY` flag (32) is set and formants are withheld, instead of reporting F2/F3 that noise has pushed off. Pitch is unaffected.
* ABI v1 unchanged apart from the additive flag.

## 0.1.0

* Formants are taken from the LPC polynomial's poles (Laguerre root finding) instead of envelope peaks, with real bandwidths; resonances wider than 500 Hz or below 1.15 × F0 are ignored.
* Automatic LPC order follows the measured pitch: two fewer coefficients at F0 ≥ 160 Hz, where sparse harmonics otherwise produce false resonances.
* Formants are measured once pitch is steady over two frames (was four) and the spectrum shows a voice-like harmonic series (≥ 5 harmonics within 35 dB up to 3.5 kHz), so short spoken vowels are measured and tones/noise are not.
* Validated on the 1,668 recordings of the Hillenbrand et al. (1995) corpus against hand-checked F1–F3: 90–98% within 10% when a reading is given, coverage 71% (men) / 91% (women) / 84% (children). See docs/FORMANT_VALIDATION.md.
* ABI v1 unchanged.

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
