# Voice analysis validation: pitch, formants and resonance — 2026-11-28

**Status: validated on human speech** (engine `voice_dsp 0.1.1`). Pitch, F1–F3 and
the resonance meter were measured against the hand-checked values of a public
research corpus of 1,668 human recordings, both as recorded and under simulated
phone-microphone, room and noise conditions. Summary figures:
[`validation/hillenbrand-2026-11-28.json`](validation/hillenbrand-2026-11-28.json)
(formant development) and
[`validation/hillenbrand-conditions-2026-11-28.json`](validation/hillenbrand-conditions-2026-11-28.json)
(final engine, all conditions).
Earlier synthetic-only notes are kept in git history.

## Corpus

Hillenbrand, Getty, Clark & Wheeler (1995), *Acoustic characteristics of American
English vowels*, JASA 97(5), [doi:10.1121/1.411872](https://doi.org/10.1121/1.411872).
45 men, 48 women and 46 children (10–12 years) reading 12 vowels in /hVd/ words,
16 kHz. Reference F1–F3 at each vowel's steady state were estimated by LPC and then
hand-corrected. Obtained from the
[santiagobarreda/hillenbrand_et_al_1995](https://github.com/santiagobarreda/hillenbrand_et_al_1995)
repository (hosted with the author's permission). The audio is used locally for
evaluation only and is **not** part of this repository or the app.

## Method

`packages/voice_dsp/tool/evaluate_h95.dart` runs the real C engine (same code as the
app) over every recording. A recording's estimate is the median of the available
native frames whose LPC window centre lies within ±30 ms of the two judges' mean
steady-state time. A recording with no available frame there counts as missing;
nothing is filled in. Reference values of 0 ("not measurable") are skipped.

Reproduce: download `h95-alldata.zip` from the repository above, unzip it and the
inner `men.zip`, `women.zip`, `kids.zip` into one folder (e.g. `build/validation-data/h95`,
which git ignores), then from `packages/voice_dsp`:

```sh
dart run tool/evaluate_h95.dart --data ../../build/validation-data/h95 --output ../../build/h95.json
```

## Pitch on human speech

Native F0 (median of frames within ±30 ms of the steady state) against the corpus's
steady-state F0, final engine 0.1.1:

| Group | Coverage | Median error | Within 5% | Gross errors (> 20%) |
|---|---|---|---|---|
| Men | 79% | 0.7% | 97.6% | 2 |
| Women | 95% | 0.5% | 97.3% | 6 |
| Children | 92% | 0.5% | 97.4% | 5 |

Engine 0.1.1 added an octave-up guard: when a strong harmonic (often F1 sitting near
2–4 × F0 in close vowels like "heed", "hid", "who'd") lets a fraction of the period
pass YIN's threshold first, a clearly deeper trough at a whole multiple is used. Gross
errors fell from 39 to 13 with no synthetic regression.

## Recording conditions (simulated on the same recordings)

Real phone microphones, rooms and noise were simulated on the corpus with fixed
seeds (`--condition`): **phone** (high-pass 150 Hz + low-pass 7 kHz), **room**
(reverberation, RT60 ≈ 0.4 s), **noise20** / **noise10** (pink noise 20 / 10 dB below
the vowel) and **phone_room** (all of phone, room and 20 dB noise). Within-10%
for F1/F2/F3, within-5% for F0, women shown (men and children in the JSON):

| Condition | F1 / F2 / F3 within 10% | F0 within 5% | Resonance meter vs clean (90% of speakers within) |
|---|---|---|---|
| Clean | 96 / 95 / 93% | 97% | — |
| Phone microphone | 96 / 95 / 93% | 97% | ±0.9 points |
| Room echo | 95 / 95 / 94% | 97% | ±4.3 points |
| Noise, 20 dB | 97 / 93 / 81% | 97% | ±7.9 points (median +1.6) |
| Phone + room + noise | 95 / 93 / 81% | 96% | ±9.2 points (median +2.1) |
| Noise, 10 dB | withheld: "too noisy" | 94% | no reading |

A phone microphone's response and a normal room barely change anything. Noise mostly
affects F3 (the weakest formant). Engine 0.1.1 therefore measures the background from
frames without voice (silence, breaths, gaps between words; a held vowel never counts)
and withholds formants when the voice is less than 15 dB above it, flagging the frame
`VD_NOISY` so the app says "Too noisy for resonance • try a quieter spot" instead of
showing numbers noise has pushed off. Pitch keeps working.

## Formant results

"Coverage" is the share of recordings with a reading at the steady state; "within
10%" is the share of those readings within 10% of the hand-checked value.

| Group (median F0) | Coverage before → after | Within 10% before (F1/F2/F3) | Within 10% after (F1/F2/F3) | Median error after |
|---|---|---|---|---|
| Men (130 Hz) | 28% → **71%** | 96 / 93 / 88% | **98 / 98 / 96%** | 1.7 / 1.2 / 0.9% |
| Women (220 Hz) | 57% → **91%** | 90 / 78 / 64% | **96 / 95 / 93%** | 1.8 / 1.2 / 1.3% |
| Children (236 Hz) | 45% → **84%** | 89 / 80 / 70% | **93 / 92 / 91%** | 1.7 / 1.5 / 1.4% |

With engine 0.1.1 (steadier pitch) coverage rose slightly further to 74% / 92% / 85%
with the same accuracy.

Synthetic regression (`tool/acoustic_regression.py`, 213 fixtures): 0 failures; formant
frames reported on tone/noise fixtures that have no vocal tract fell from 247 to 71.

## What changed in the engine (0.0.4 → 0.1.0)

1. **Formants from LPC poles.** Roots of the LPC polynomial (Laguerre's method with
   deflation and polishing) give each resonance's frequency and real bandwidth.
   Poles separate formants that merge into one envelope peak. Resonances wider than
   500 Hz, outside 90 Hz…ceiling, or below 1.15 × F0 (the voice source) are ignored;
   the first three ordered poles with F1 150–1200 Hz, F2 ≤ 3500 Hz, F3 ≤ 5000 Hz and
   ≥ 100 Hz spacing are reported.
2. **Pitch-adaptive LPC order.** The automatic order (2 + analysis rate in kHz = 12)
   drops by two when the measured F0 is ≥ 160 Hz. Sparse harmonics otherwise get
   fitted as false resonances: on women and children this alone raised F2/F3
   within-10% from 64–80% to 91–95%. The rule follows the measured pitch, never an
   assumption about the speaker.
3. **Shorter warm-up.** Formants are measured once pitch agrees over two frames
   (was four). Steady states in spoken vowels often come 40–60 ms after voicing; the
   old 80 ms warm-up missed most of them (the main cause of low coverage).
4. **Voice-like guard.** At least five harmonics of F0 (four at very high pitch) must
   stand ≥ 6 dB above their neighbouring dips and within 35 dB of the strongest bin,
   up to 3.5 kHz. Real voices pass easily; tones with a few partials do not.

## Resonance meter

Raw formants mostly reflect *which vowel* is said. The meter (`lib/core/models/resonance.dart`)
matches each F1–F3 triple to the closest of 12 vowel templates (adult geometric means
from the corpus) and reports the mean log difference: a uniform up/down shift of the
whole formant pattern, the classic log-mean speaker normalisation. Brighter = formants
higher than average for that vowel. Live and replay readings are the median of the
last 3 s (at least 8 frames); a session's reading is the median of all its frames.

Measured with the app's own estimates on the corpus:

| | Men | Women | Boys | Girls |
|---|---|---|---|---|
| Median shift (log) | −0.078 | +0.076 | +0.128 | +0.176 |
| Meter (0–100) | 27 | 61 | 73 | 84 |

- **Vowel effect largely removed:** women's median per vowel stays between +0.04 and
  +0.10 for 11 of 12 vowels (/u/ in "who'd": +0.01).
- **Separation:** a single vowel puts a man below a woman 92% of the time (AUC 0.923);
  averaged per speaker 99.6%.
- **Noise:** one speaker's single vowels vary by about ±7% (SD 0.073 log), hence the
  3-second median.
- The "Typical masculine/feminine" marks are the adult men's and women's medians above.

## Limits

- The corpus is studio-quality read speech from American English speakers recorded
  in 1995. Phone microphones, rooms and noise were *simulated* on it (above); individual
  phone models, automatic gain control and other languages/accents have not been
  measured. Compare sessions made the same way.
- Open vowels are the hardest at higher pitch: all three formants within 10% for
  "hod"/"hawed" in 80–84% (women) and 71% (children) of readings, against 85–97%
  for most other vowels. A sustained vowel or a few seconds of speech (the meter's
  median) smooths this out.
- Coverage is lower for men's steady states (71%) mainly because pitch must first be
  steady for two frames; very short vowels may not be measured.
- Resonance describes sound (formant scaling, which training changes through larynx
  height, tongue and lip shape). It is not a measure of gender, identity or vocal-tract
  size, and the marks are population averages, not targets anyone must reach.
- `BaselineQualityGate` (personal same-vowel baselines) remains disabled; it was not
  part of this validation.
