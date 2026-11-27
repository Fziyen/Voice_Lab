# Formant validation — 2026-10-11

**Experimental estimates; no validated personal-baseline gate.** Engine 0.0.3
changes pitch selection, not LPC/default formant settings. Formant availability
can nevertheless change because pitch/periodicity gate the estimator. F1/F2/F3
are acoustic estimates; they do not directly measure gender, vocal size or progress.
Same-vowel comparisons remain the primary planned interpretation workflow.

## Algorithm and explicit limits

Bandlimited resampling to twice the ceiling, default 10 kHz for 5 kHz ceiling;
50 Hz pre-emphasis; centred 50 ms Hamming support; autocorrelation LPC with
Levinson-Durbin, automatic order 12 at default rate; 10 Hz envelope peak grid.
Width/proximity/ordering/plausibility/residual checks select all three or return
unavailable. Four stable pitch frames and periodicity >0.9 precede selection.
Residual ratio 0.0001…0.8, peak widths 30…700 Hz, F1≤1200/F2≤3500/F3≤5000 Hz.
These are heuristics, not calibrated confidence. Peaks are envelope maxima, not
root-derived pole frequencies; bandwidth is an envelope-width approximation.
Diagnostics expose actual residual/fit/candidates/reasons, not a confidence score.
Ceiling 4500…6000, even order 6…18/automatic and support 20…50 ms are research
FFI/CLI controls; the live UI still uses fixed defaults.

Sparse harmonics, high F0, close F1/F2, source tilt, noise, breathiness/creak,
nasal zeros, vowel changes, room response, AGC/noise suppression and microphones
can invalidate the all-pole assumptions or shift peaks. Ordered/stable output can
still be wrong. Manual-review and same-device context remain necessary.
Praat likewise documents LPC assumptions and setting sensitivity in its
[formant FAQ](https://praat.org/manual/FAQ__Formant_analysis.html).

## Current measured studies

[213-fixture report](validation/acoustic-regression-2026-10-11.json): 9 ideal
120 Hz source-filter vowels at three sample rates produced **315/315** ordered
central triples within the intentionally broad ±220 Hz engineering band.
At 240 Hz only **182/315** triples were available; at 400 Hz **105/315**. This
missingness is shown, not filled with last values. At 48 kHz/120 Hz, median
a/i/u estimates are 710/1080/2500, 360/2290/2990, 390/810/2180 Hz versus known
resonator centres 700/1100/2500, 300/2300/3000, 350/800/2200 Hz. Largest adjacent
jumps on these three clean cases were 10 Hz. Ideal poles are not human formants.

Reran `tool/compare_praat.py`: **152 comparisons complete**, 19 explicitly
synthetic WAVs × ceilings 4500/5000/5500/6000 × Praat maximum formants 5/6.
[Full report/settings/hashes](validation/praat-m5-2026-10-11.json). Praat 7.0.02
(2026-08-26); executable SHA256 recorded. Each comparison normally has 75 central
frames, with missingness and no-value controls separate from paired errors.
No per-comparison performance threshold or human accuracy pass was declared.

Default ceiling 5000, Praat 5 median **indexed** native–Praat absolute differences:

| Synthetic vowel / F0 | Native missing triples | F1 / F2 / F3 difference Hz |
|---|---:|---|
| a / 120 | 0% | 8.82 / 9.10 / 825.27 |
| i / 120 | 0% | 15.67 / 719.65 / 700.23 |
| u / 120 | 0% | 7.72 / 15.94 / 509.44 |
| i / 240 | 40% | 24.11 / 812.11 / 661.06 |
| i / 400; u / 240 or 400 | 100% | Unavailable |
| u / 120, 10 dB SNR | 64% | 178.17 / 332.49 / 393.95 |

Praat often inserts extra poles between ideal resonances. Native F3 near 2500 Hz
versus Praat's indexed F3 near 1675 Hz in a120 is a large disagreement, even when
native is close to the known synthetic centre. No automatic reindexing hides it.
Increasing Praat to 6 formants changes these errors substantially. They are tool
disagreements, not proof either algorithm is ground truth. Noisy u120 is a clear
native failure: median F2 2100 versus known 800; maximum adjacent F2/F3 jumps
1350/1530 Hz. Native can label an ordered triple available while it is wrong.
Pure tones/noise/silence/clipped controls suppressed native triples; Praat may
still emit poles on those controls. Native suppression is not speech validation.

## Exact reproducible comparison

```sh
python3 tool/generate_fixtures.py
python3 tool/compare_praat.py --praat /path/to/Praat \
  --dart /path/to/flutter/bin/cache/dart-sdk/bin/dart --output build/praat-NEW
```

Praat Burg time step .020 s, effective Gaussian window .025 s (actual support
.050 s), pre-emphasis50, max formants 5 and6, ceiling sweep above. Native Hamming
.050 s has different effective weighting; this is not matched-window equivalence.
Query exact native pitch/LPC centres with linear reference interpolation; keep
undefined values missing. Praat raw-autocorrelation pitch65…600,15 candidates,
accurate off, silence .03/voicing .45/octave cost .01/jump .35/voiced-unvoiced .14.
The official [Burg manual](https://praat.org/manual/Sound__To_Formant__burg____.html)
describes the resampling, weighting and order choices; inspect spectrogram/poles
when a setting change alters candidate identity. Do not choose ceiling by gender.

## Human protocol and baseline release gate

No human data exists in this repository or current study. Use the existing
[consented collection](reference-recording.md) and
[reviewed corpus protocol](vowel-reference-validation.md), preserving receipts,
actual/requested format provenance, vowel, device, distance/environment, stable
intervals and settings/hash/version. Collect repetitions /a i u/, varied F0 and
source quality, quiet/noisy and multiple device responses; never conflate vowels.
Independent reviewer inspects waveform, spectrum and Praat candidate paths before
declaring reference intervals/uncertainty. Freeze development/held-out splits by
participant/device; do not tune and evaluate on the same takes. Report coverage,
per-formant errors, false eligible windows, rejection causes and subgroup failures.

`BaselineQualityGate` remains **research-only / canSave=false for every state**.
Current frozen checks: 2 s/30 snapshots, periodicity≥.8, RMS −45…−3 dBFS,
F1/F0≥2.5, ordered valid data plus the existing variation/gap gate. Analysis key
now includes engine version 0.0.3 so evidence never crosses an algorithm revision.
Tests explicitly show stable wrong formants can pass candidate steadiness.
Before enabling Save, preregister tolerances/false-acceptance targets with expert
review, evaluate held-out real takes and repeatability, then version/provenance
baseline storage and show same-vowel differences with uncertainty. Do not certify
the gate from the synthetic ±220 Hz band or the timing/performance test.

