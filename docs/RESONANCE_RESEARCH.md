# Resonance research decisions

**Update 2026-11-28:** formants are now validated on 1,668 human recordings and the
app shows a vowel-normalised resonance meter (log-mean formant shift against 12
vowel templates). Method, results and limits: [FORMANT_VALIDATION.md](FORMANT_VALIDATION.md).
It is a description of sound, not a gender, vocal-size, passing or improvement
score. The 2026-10-11 decisions below are kept for context; the comparison table's
"formant ratios or frequency normalization" row is the approach now used, and the
other approaches remain research-only.

## 2026-10-11 decisions

## Candidate comparison approaches

| Approach | Useful question | Confounds / prerequisites | Decision |
|---|---|---|---|
| Within-person same-vowel robust F1/F2/F3 medians and uncertainty | How did this repeated vowel differ from my own reference? | Accurate candidate identity, repeated takes, same routing/settings, stable interval, F0/source changes | Prioritize after held-out validation; baseline Save stays disabled |
| LPC/spectral-envelope inspection | Which peaks are supported, and why did an estimate fail? | Harmonic sparsity, order/ceiling, noise/room/device, source tilt | Existing offline diagnostic export only; no feedback score |
| Formant ratios or frequency normalization | Can a comparison separate articulation from global scaling? | Division propagates uncertainty; vowel identity and estimation errors remain; within-speaker normalization needs a representative vowel set | Research only; no live normalization or universal target |
| Formant dispersion / vocal-tract-length estimates | Does a constrained model explain frequency scaling? | Uniform-tube/area-function assumptions, need reliable higher formants, articulation/source/mic, multiple tract shapes can share frequencies | No production size readout; F1–F3 alone are inadequate justification |
| Spectral tilt/cepstral measures | What source/voice-quality changes occurred? | Level, F0, window, source-filter coupling, microphone response and breath/noise | Future voice-quality study; do not relabel centroid/tilt as resonance |

This table is a project research decision, not a validated treatment recommendation.
Same-vowel measurements can change through articulation without being better or
worse. A higher F2 in free speech can reflect a different vowel distribution.
Use personal labels and neutral changes; keep pitch and resonance equally visible.

[Lammert & Narayanan (2015)](https://sail.usc.edu/span/pdfs/lammert2015short.pdf)
investigate tract-length estimation with simulated tracts and synchronized MRI/
speech, emphasize higher-formant information, and discuss ambiguity between tract
shape and length. Their validation does not validate this app's three envelope
peaks, changing speech, training outcomes or gender perception. Consequently we
defer any anatomical/size inference. The [Praat Burg documentation](https://praat.org/manual/Sound__To_Formant__burg____.html)
also describes vowel-dependent ceiling sensitivity and large individual variation.
This motivates reviewing a person's repeated vowels/settings rather than choosing
analysis settings automatically from a gender goal.

## Next bounded research experiment

1. Consent, collect and independently annotate repeated /a i u/ on this Mac and
   one additional device. Keep participant/device held-out splits and frozen
   original WAVs local; record versions/route/settings and environmental context.
2. Evaluate candidate identity, missingness and source/F0 dependence using current
   diagnostic envelopes and fixed Praat settings. Include noisy and stable-but-wrong
   intervals; report failed matches without nearest-pole relabeling.
3. Assess within-vowel repeatability/uncertainty before rendering comparisons.
   Expert review must define acceptable error and false-baseline acceptance, with
   a named scope. If results are inadequate, improve/reject the estimator rather
   than add a generalized score.

No new production feature flag, dataset dependency or cloud service is required.
Research CLI controls are already explicit/offline. Human collection, clinical
content and any perception study require separate informed scope; no recording
was collected automatically for this milestone.
