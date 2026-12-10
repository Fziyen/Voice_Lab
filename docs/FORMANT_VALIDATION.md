# Voice analysis validation: formants and resonance — 2026-12-03

**Engine `voice_dsp 0.1.2`, resonance meter v3.** This replaces the 2026-11-28
validation, which compared the app against one corpus whose reference values were
measured the same way the app measures them. Three independent tests are now used:
synthetic voices with exactly known formants, real voices where only pitch or only
formants were changed, and the original corpus as whole-speaker takes under
simulated recording conditions. Summary figures:
[`validation/resonance-2026-12-03.json`](validation/resonance-2026-12-03.json).
The earlier formant development figures remain in
[`validation/hillenbrand-2026-11-28.json`](validation/hillenbrand-2026-11-28.json)
and [`validation/hillenbrand-conditions-2026-11-28.json`](validation/hillenbrand-conditions-2026-11-28.json).
How compressed recordings (imported voice memos) affect the readings was measured
on 2026-12-10: [Compressed recordings](#compressed-recordings).

## Why the earlier validation wasn't enough

1. **Its references share the app's biases.** The Hillenbrand et al. (1995) formant
   values were measured by LPC and hand-corrected for gross errors. LPC's subtle
   biases (F1 pulled towards the voice's harmonics, especially at higher pitch) are
   in both, so they cancel out and look like accuracy.
2. **Pitch and resonance move together in it.** Men speak lower *and* have darker
   formants than women. A meter that partly followed pitch would still separate them
   almost perfectly. For voice training this is the most important property: raising
   pitch alone must not make the meter say "brighter".
3. **It used one hand-picked frame per word**, not the running readings the app shows.

## The three tests

### 1. Synthetic voices with known formants (ground truth)

A source-filter synthesizer (KLGLOTT88 glottal pulse with jitter, shimmer, vibrato,
declination and breath noise, through five Klatt formant resonators, after 0.4 s of
quiet room noise) produces voices whose formants are known exactly. **288 synthetic
speakers**: 12 vowels × 6 vocal-tract scales (formants × 0.86 … 1.22) × 4 random
voices (open quotient, spectral tilt, breathiness, jitter, shimmer, formant
bandwidths, and ±3% individual formant deviations, since real speakers are not exact
scaled templates). **Every speaker is rendered at 100, 130, 160, 190, 220, 260 and
300 Hz**, so any change in the reading across pitches is pitch leaking into
resonance. The true reading is log(scale).

### 2. Real voices, one thing changed (Praat)

Every corpus recording was resynthesised by Praat with **only the pitch moved**
(PSOLA, −4, +4 and +7 semitones; the meter should not move) or **only the formants
scaled** (Change gender, × 1.08 and × 0.93 at the same pitch; the meter should move
by log(ratio) = +0.077 / −0.073). Each speaker's reading is compared with an
unshifted resynthesis, so Praat's own small effects cancel.

Caveat, measured on synthetic vowels: Praat's formant scaling under-moves F1 at
higher pitch (median 1.04 for a 1.08 shift; F2 and F3 move correctly), and PSOLA pitch
shifts disturb F1 by −9…+21% on high voices. This test is therefore reliable for F2,
F3 and lower voices; the formant-change gains below understate the true gain.

### 3. Real speakers (Hillenbrand corpus)

45 men, 48 women and 46 children reading 12 vowels in /hVd/ words
([doi:10.1121/1.411872](https://doi.org/10.1121/1.411872); audio from the
[santiagobarreda/hillenbrand_et_al_1995](https://github.com/santiagobarreda/hillenbrand_et_al_1995)
repository, used locally and not part of this repository or the app). Each
speaker's 12 words are joined into one ~4 s take and analysed like a session: one
reading per speaker and rolling 3-second readings like the live meter. No formant
reference is needed to judge group separation or how much the reading depends on
the vowel. The same takes were also run with a simulated phone microphone (high-pass
150 Hz, low-pass 7 kHz), a small live room (RT60 ≈ 0.4 s), pink noise 20 dB and 10 dB
below the voice, and phone + room + noise, all with fixed seeds.

## Results

### Pitch leaking into resonance

| | Before | After |
|---|---|---|
| Synthetic: one voice's reading across 100–300 Hz, typical range | 0.062 | **0.042** |
| Synthetic: same, worst 10% of voices | 0.329 | **0.091** |
| Synthetic: high pitch (260–300 Hz) minus low (100–130 Hz), mean | −0.024 | **−0.010** |
| Real voices, pitch +7 semitones: mean change | +0.012 | **+0.009** |
| Real voices, pitch +7 semitones: 90% of speakers within | ±0.036 | **±0.029** |

For scale: the whole meter spans 0.45, and the typical adult man and woman are 0.14
apart. Before, 1 in 10 synthetic voices could move by most of that gap from pitch
alone; now the worst 10% move by about a fifth of the meter across a threefold
pitch range.

### Following real resonance changes

| | Before | After |
|---|---|---|
| Synthetic: reading vs true scale, slope (ideal 1.00) | 0.93 | **0.96** |
| Synthetic: reading error, median / 90th percentile (log) | 0.020 / 0.056 | **0.018 / 0.047** |
| Real voices, formants × 1.08 (ideal +0.077) | +0.046 | **+0.055** |
| Real voices, formants × 0.93 (ideal −0.073) | −0.053 | **−0.058** |

### Real speakers and recording conditions

| Condition | Speaker separation (AUC, per speaker / live 3 s) | Reading vs clean, 90% of speakers within | Vowel effect (women) |
|---|---|---|---|
| Clean | 0.997 / 0.992 → **0.997 / 0.995** | — | 0.070 → **0.053** |
| Phone microphone | 0.997 / 0.992 → 0.997 / 0.995 | ±0.004 → **±0.003** | 0.069 → **0.052** |
| Room echo | 1.000 / 0.985 → 0.999 / 0.990 | ±0.014 → **±0.013** | 0.074 → **0.045** |
| Noise 20 dB | 0.989 / 0.977 → 0.990 / 0.979 | ±0.039 → **±0.024** (bias +0.013 → +0.006) | 0.080 → 0.100 |
| Phone + room + noise | 0.972 / 0.975 → 0.972 / 0.975 | ±0.043 → **±0.030** (bias +0.013 → +0.008) | 0.084 → 0.091 |
| Noise 10 dB | withheld: "too noisy" | — | — |

"Vowel effect" is the range of per-vowel median readings from single words (ideal 0).
In noise it rises a little with the new meter because it leaves out frames that fit
no vowel, so short back-vowel words ("who'd", "hood") keep fewer, noisier frames.
Whole takes, which is what the meter shows, are steadier in noise than before
(column 3). Single words get a reading more often than before: 83% clean (was 75%)
and 75% in 20 dB noise (was 67%).

Speaker readings after: men −0.085, women +0.057, boys +0.118, girls +0.168. The
"Typical masculine / feminine" marks are the adult men's and women's values.

### Formant accuracy

Synthetic ground truth (true formants known): median error **F1 3.1%, F2 0.8%,
F3 0.8%**; within 10%: F1 89%, F2 98%, F3 99%. F1 is the weak spot: it sits among the
lowest harmonics, so individual readings can be off by 5–10% at higher pitch.
Against the corpus's hand-checked steady-state values: within 10% F1 96%, F2 95%,
F3 93%; gross errors (> 20%) 0.7% / 2.7% / 4.8%; 84% of recordings have a reading at
the steady state. These are unchanged by this work (formant estimation is unchanged).

## What changed

### Resonance meter v3 (`lib/core/models/resonance.dart`)

The meter still matches formants to 12 vowel templates (adult geometric means from
the corpus) and reports the log-mean shift, a uniform up/down scaling of the whole
formant pattern. Four changes:

1. **F1 counts less, and less still at higher pitch.** F1 is the formant most
   entangled with pitch: it sits among the lowest harmonics, which spread further
   apart as pitch rises. Its weight is 0.25 up to 150 Hz, falling linearly to 0.05 at
   300 Hz; F2 and F3 share the rest. A fixed half weight alone took the synthetic
   typical pitch swing from 0.062 to 0.051; fading it with pitch took the full meter
   from 0.047 / 0.106 to 0.042 / 0.091 (typical / worst 10%) and the real-speaker
   vowel effect from 0.061 to 0.053, with no other measure worse.
2. **Frames that fit no vowel are left out** (best weighted fit worse than 0.10 log
   RMS), instead of being forced onto the nearest vowel. The biggest single gain: when
   LPC places a spurious resonance below the real F1, every formant label shifts down
   one slot and the old meter read about 0.5 too dark for that voice at that pitch.
   Synthetic worst-10% pitch swing 0.326 → 0.106; noise robustness doubled.
3. **Ambiguous frames settle on a consistent scale.** Some formant patterns fit two
   vowels at very different vocal-tract scales (a dark "had" looks like a bright
   "heard"), so a tiny F1 change flipped the reading by 0.3–0.4. The vowel is now
   chosen with a preference for typical scales (spread 0.2 around the adult average),
   then re-chosen near the window's first estimate (spread 0.1). This only picks the
   vowel; the reading is always the measured difference. A uniform scaling of every
   formant still moves the reading by exactly log(scale), at any pitch.
4. **A reading needs 6 usable frames** (was 8), about 120 ms of clear vowel. Single
   words with a reading: 68% → 83% clean, 56% → 75% in noise, and the vowel effect
   fell; nothing else changed.

### Engine 0.1.2: background noise only from real pauses

The noise gate compares the voice with the quietest recent frames without voice and
withholds formants below 15 dB. Frames where pitch briefly failed *inside* a voice
(onset, a breathy "h", a creaky or jittery cycle) were counted as background, so a
voice that started without a quiet moment could become its own noise floor and get
"too noisy". Now only silence and frames at least 40 ms away from voice on both sides
count. Synthetic voices without a quiet lead-in: falsely "too noisy" frames 703 → 3;
corpus coverage unchanged in every condition; 10 dB noise is still withheld; 213
synthetic regression fixtures pass.

## Tried and not adopted

- **Discrete all-pole modelling (DAP)**, which fits the vocal-tract model only to the
  harmonics: on synthetic voices it cut F1 error (3.1% → 2.3%) and removed the
  pitch drift, but on real speech F2/F3 gross errors rose from 2.7% / 4.8% to 9% / 13%
  (harmonic amplitudes above ~2 kHz are too noisy in real voices).
- **Template-guided formant labelling** (choosing which LPC poles are F1–F3 by vowel
  fit): excellent on synthetic voices, but on real speech F3 gross errors rose from
  4.4% to 17% (real spectra have extra resonances that fit the templates too).
- **DAP for F1 only** (the normal F2/F3, DAP's F1 at 160 Hz and above when within 15%
  of the normal F1): synthetic F1 error 3.1% → 2.7% and pitch swing 0.047 / 0.106 →
  0.038 / 0.086, but on real speech F1 within 10% of the hand-checked values fell from
  95% to 92% and live separation from 0.995 to 0.991. Those references share LPC's
  bias, so this is not proof DAP is wrong, but real speech gave no support for it.
- **Choosing the LPC order by vowel fit** instead of switching at 160 Hz: no gain once
  the new meter was in place.
- **Smoothing formant tracks** (median over 3–5 frames) before the meter: no gain.

These were rejected because synthetic voices are cleaner than real ones; every
change had to hold on real speech too.

## Pitch

Unchanged from engine 0.1.1: native F0 against the corpus's steady-state F0 is within
5% for 97% of readings (men 79%, women 95%, children 92% coverage; 13 gross errors in
1,668).

## Intonation

Intonation (the live "Melody" readout, the session card and the History trend)
comes from the cleaned pitch line, in semitones from the speaker's own median:
range is the 10th–90th percentile spread, movement the semitones travelled per
second on a 100 ms contour, and a phrase (ended by a pause over 250 ms) is rising,
falling or level by its pitch change over the last 300 ms (±1 semitone). It is
checked on contours with known answers:

| Test | Expected | Measured |
|---|---|---|
| ±3 semitones at 0.5 Hz, range / movement | 5.71 st / 6.0 st/s | 5.68 / 5.85 |
| Same melody through the real engine (synthetic voice) | 5.71 / 6.0 | 5.65 / 5.90 |
| Same melody at 110 Hz and at 330 Hz | identical | identical (to 1e-6) |
| Every 17th frame an octave error | unchanged | range −0.01%, movement +0.2% |
| Steady pitch with ±0.25 st frame jitter | level | range 0.25 st, movement 0.7 st/s |
| Rising, falling and level phrase endings | 1 / 1 / 1 | 1 / 1 / 1 |

There are no population marks: fair "typical" values would need natural running
speech, which this corpus does not have, so readings are compared with the
speaker's own earlier sessions. What is said changes the melody, so sessions
reading the same text compare best.

## Compressed recordings

Measured on 2026-12-10 for importing voice memos and other recordings (M4A/AAC,
MP3), with the same engine and meter. Figures:
[`validation/compressed-2026-12-10.json`](validation/compressed-2026-12-10.json).

**Method.** Each of the 139 corpus speakers' 12 words were joined into one take, as
in the conditions test, upsampled to 48 kHz like a phone recording and encoded in
mono: AAC and HE-AAC with Apple's encoder, MP3 with LAME. Each file was decoded with
Apple's decoder, the one the app uses on iPhone, iPad and Mac, then aligned with the
original and analysed. Every version is compared with the same take uncompressed,
both in a quiet room and in the noisy room (a small room and pink noise 20 dB below
the voice, added before encoding). "Phone quality" is the take at 8 kHz sampling with
no codec, the best a phone call or an AMR file can do.

| File | Resonance vs uncompressed: median shift / 90% of speakers within / worst | Pitch median: 90% of speakers within / worst | Voiced frames kept |
|---|---|---|---|
| AAC 128 kbps | 0.000 / ±0.002 / 0.024 | 0.1 / 0.4 Hz | 99.9% |
| AAC 96 kbps | 0.000 / ±0.002 / 0.012 | 0.1 / 1.2 Hz | 99.9% |
| AAC 64 kbps | 0.000 / ±0.004 / 0.012 | 0.2 / 1.4 Hz | 99.6% |
| AAC 48 kbps | 0.000 / ±0.004 / 0.007 | 0.3 / 1.6 Hz | 99.4% |
| AAC 32 kbps | −0.001 / ±0.006 / 0.009 | 0.6 / 2.7 Hz | 97.9% |
| HE-AAC 32 kbps | 0.000 / ±0.007 / 0.016 | 0.7 / 7.8 Hz | 97.1% |
| HE-AAC 24 kbps | −0.002 / ±0.008 / 0.034 | 0.7 / 3.1 Hz | 96.4% |
| MP3 128 kbps | 0.000 / ±0.002 / 0.007 | 0.0 / 1.1 Hz | 99.9% |
| MP3 96 kbps | 0.000 / ±0.002 / 0.010 | 0.1 / 1.3 Hz | 99.9% |
| MP3 64 kbps | 0.000 / ±0.004 / 0.016 | 0.2 / 2.2 Hz | 99.6% |
| MP3 48 kbps | 0.000 / ±0.005 / 0.011 | 0.3 / 2.0 Hz | 99.2% |
| MP3 32 kbps | 0.000 / ±0.006 / 0.031 | 0.5 / 2.6 Hz | 98.1% |
| Phone quality (8 kHz, no codec) | −0.005 / ±0.016 / 0.087 | 0.5 / 2.5 Hz | 99.7% |

In the noisy room, 90% of speakers stay within ±0.005 to ±0.008 at 64 kbps and up
(AAC and MP3), and within ±0.011 to ±0.012 at 24–48 kbps. Median shifts stay within
±0.002. For scale, room echo alone moves readings ±0.013 and the noisy room itself
±0.030 (90% of speakers, above). Speaker separation (AUC 0.997 / 0.995 quiet,
0.973 / 0.974 noisy) changes by at most 0.003 at any bit rate, and formant accuracy
(F1/F2/F3 within 10%) by at most 2.4 points in the quiet room and 3.2 in the noisy
one.

- **Pitch** is unaffected in practice: speakers' median pitch moves under 1 Hz for 90%
  of them at every bit rate.
- **At 64 kbps and up**, resonance moves less than a third as much as room echo does.
- **At 24–48 kbps** most readings barely move. The two largest single shifts in the
  quiet room (0.034 and 0.031) are children's voices, both towards darker. In the
  noisy room the largest (0.084 and 0.089) are two women; one of them reads brighter
  at some bit rates and darker at others, which points to noise rather than a
  consistent lean.
- **Phone quality reads darker**, more so for higher voices: group medians move by
  −0.003 (men), −0.001 (women), −0.010 (boys) and −0.019 (girls), and one girl's
  reading by −0.087, probably because children's upper formants sit near the 4 kHz
  edge of 8 kHz audio.

The app shows a note on an imported session when its file is phone quality (8 kHz
or less) or under 24 kbps, which is below what was measured: resonance may read a
little darker or less steadily, and pitch isn't affected. Android phones decode with
their own AAC and MP3 decoders, which implement the same standards but weren't part
of this measurement.

## Limits

- **F1 at higher pitch remains the weakest measurement**; single frames can be off by
  5–10%. The 3-second median and F1's lower weight limit how much this reaches the
  meter, but large pitch changes can still nudge it (worst 10% of synthetic voices:
  0.091 across 100–300 Hz).
- **Short utterances** may not get a reading: a reading needs 6 frames that fit a
  vowel (single words: 83% clean, 75% in 20 dB noise). Keep talking or hold a vowel.
- The app says this the first time the meter appears: the reading is an estimate
  and a guide, best for comparing your own practice recorded the same way, and it can
  be hidden there or in Settings › Graphs.
- **Imported recordings** were measured down to 24 kbps (AAC, HE-AAC, MP3) and at
  8 kHz without a codec; lower bit rates and real AMR files weren't. Imports of those
  carry a note that resonance may read darker.
- Real speakers are American English adults and children recorded in 1995; phone,
  room and noise conditions are simulated. Other languages' vowels (for example
  front rounded vowels) are not among the templates and may fit less well. Compare
  sessions recorded the same way.
- Resonance describes sound (formant scaling, which training changes through larynx
  height, tongue and lip shape). It is not a measure of gender, identity or
  vocal-tract size, and the marks are population averages, not targets.

## Reproducing

The evaluation scripts (synthesizer, ground-truth grid, Praat variants, corpus
streams, conditions, before/after report) are kept on the maintainer's machine, not in
this repository. They drive the same C engine as the app (`packages/voice_dsp/src`)
in 10 ms chunks like the app's analysis worker, and the app's meter is checked to
match the evaluated one to 1e-9 on 496 real speech windows.
