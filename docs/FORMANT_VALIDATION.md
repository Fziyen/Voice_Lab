# Voice analysis validation: formants and resonance — 2026-12-13

**Engine `voice_dsp 0.1.3`, resonance meter v3.** On 2026-12-13 formant estimation
moved to weighted linear prediction with a flat resampler
([Engine 0.1.3](#engine-013-weighted-linear-prediction)), and every figure below was
measured again. The 2026-12-03 validation replaced the 2026-11-28 one, which
compared the app against one corpus whose reference values were measured the same
way the app measures them. Three independent tests are used: synthetic voices with
exactly known formants, real voices where only pitch or only formants were changed,
and the original corpus as whole-speaker takes under simulated recording
conditions. Summary figures:
[`validation/resonance-2026-12-13.json`](validation/resonance-2026-12-13.json)
(engine 0.1.2 vs 0.1.3) and
[`validation/resonance-2026-12-03.json`](validation/resonance-2026-12-03.json)
(meter v2 vs v3). The earlier formant development figures remain in
[`validation/hillenbrand-2026-11-28.json`](validation/hillenbrand-2026-11-28.json)
and [`validation/hillenbrand-conditions-2026-11-28.json`](validation/hillenbrand-conditions-2026-11-28.json).
How compressed recordings (imported voice memos) affect the readings was measured
on 2026-12-10 and again with engine 0.1.3:
[Compressed recordings](#compressed-recordings).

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

| | Meter v2, engine 0.1.1 | Meter v3, engine 0.1.2 | Engine 0.1.3 |
|---|---|---|---|
| Synthetic: one voice's reading across 100–300 Hz, typical range | 0.062 | 0.042 | **0.023** |
| Synthetic: same, worst 10% of voices | 0.329 | 0.091 | **0.069** |
| Synthetic: high pitch (260–300 Hz) minus low (100–130 Hz), mean | −0.024 | −0.010 | **−0.007** |
| Real voices, pitch +7 semitones: mean change | +0.012 | +0.009 | +0.009 |
| Real voices, pitch +7 semitones: 90% of speakers within | ±0.036 | ±0.029 | **±0.026** |

For scale: the whole meter spans 0.45, and the typical adult man and woman are 0.14
apart. With meter v2, 1 in 10 synthetic voices could move by most of that gap from
pitch alone; now half of them move by 0.023 or less and the worst 10% by about a
seventh of the meter across a threefold pitch range.

### Following real resonance changes

| | Meter v2, engine 0.1.1 | Meter v3, engine 0.1.2 | Engine 0.1.3 |
|---|---|---|---|
| Synthetic: reading vs true scale, slope (ideal 1.00) | 0.93 | 0.96 | **0.97** |
| Synthetic: reading error, median / 90th percentile (log) | 0.020 / 0.056 | 0.018 / 0.047 | **0.016 / 0.039** |
| Real voices, formants × 1.08 (ideal +0.077) | +0.046 | +0.055 | **+0.070** |
| Real voices, formants × 0.93 (ideal −0.073) | −0.053 | −0.058 | **−0.064** |

With engine 0.1.3, 90% of the real voices land within 0.017 of the ideal change for
formants × 1.08 and within 0.020 for × 0.93 (engine 0.1.2: 0.044 and 0.028).

### Real speakers and recording conditions

Engine 0.1.2 → 0.1.3, both with meter v3 (meter v2 figures:
[`validation/resonance-2026-12-03.json`](validation/resonance-2026-12-03.json)):

| Condition | Speaker separation (AUC, per speaker / live 3 s) | Reading vs clean, 90% of speakers within | Vowel effect (women) |
|---|---|---|---|
| Clean | 0.997 / 0.995 → 0.998 / 0.994 | — | 0.053 → **0.048** |
| Phone microphone | 0.997 / 0.995 → 0.997 / 0.993 | ±0.003 → ±0.005 | 0.052 → **0.044** |
| Room echo | 0.999 / 0.990 → 0.997 / 0.987 | ±0.013 → **±0.008** | 0.045 → 0.058 |
| Noise 20 dB | 0.990 / 0.979 → **0.994 / 0.989** | ±0.024 → **±0.015** (bias +0.006 → +0.002) | 0.100 → **0.083** |
| Phone + room + noise | 0.972 / 0.975 → 0.971 / 0.973 | ±0.030 → **±0.019** (bias +0.008 → +0.004) | 0.091 → **0.069** |
| Noise 10 dB | withheld: "too noisy" | — | — |

"Vowel effect" is the range of per-vowel median readings from single words (ideal 0).
It is higher in noise than in a quiet room because the meter leaves out frames that
fit no vowel, so short back-vowel words ("who'd", "hood") keep fewer, noisier
frames. Two figures got slightly worse with engine 0.1.3: the vowel effect in room
echo (0.045 → 0.058) and the phone microphone's difference from clean (±0.003 →
±0.005, still the smallest of any condition). Single words get a reading 84% of the
time clean (engine 0.1.2: 83%, meter v2: 75%) and 78% in 20 dB noise (75%, 67%).

Speaker readings with engine 0.1.3: men −0.080, women +0.055, boys +0.116, girls
+0.168 (engine 0.1.2: −0.085, +0.057, +0.118, +0.168). The "Typical masculine /
feminine" marks are the adult men's and women's values and moved with them. Half
of the speakers' readings changed by 0.005 or less, 90% by under 0.017, and none by
more than 0.025.

### Formant accuracy

Synthetic ground truth (true formants known): median error **F1 1.6%, F2 0.5%,
F3 0.6%** (engine 0.1.2: 3.1%, 0.8%, 0.8%); within 10%: F1 96%, F2 99%, F3 99% (89%,
98%, 99%). F1 is still the weakest: it sits among the lowest harmonics, so single
readings at higher pitch can be off by several percent.

Against the corpus's hand-checked steady-state values: within 10% F1 93%, F2 96%,
F3 97% (engine 0.1.2: 96%, 95%, 93%); gross errors (> 20%) 1.1% / 0.6% / 1.5% (0.7% /
2.7% / 4.8%); 85% of recordings have a reading at the steady state (84%). F1 moved
away from the hand-checked values (median difference 1.7% → 2.6%) while it moved
closer to the truth on synthetic voices. The hand-checked values were measured with
autocorrelation LPC, so they share its pull towards the harmonics
([Why the earlier validation wasn't enough](#why-the-earlier-validation-wasnt-enough)),
and F1's low weight in the meter limits what either does to readings.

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

### Engine 0.1.3: weighted linear prediction

Three changes to how formants are estimated (`packages/voice_dsp/src/voice_dsp.c`).
Candidates were prototyped in Python against all three tests, and the chosen ones
were measured again in the C engine, which matches the prototype to within 0.005 on
every measure above.

1. **Weighted linear prediction.** Autocorrelation LPC fits the whole 50 ms window
   evenly, so at higher pitch the widely spaced harmonics pull the poles, F1 most.
   Weighted LP is a covariance fit in which each sample's prediction error counts in
   proportion to the energy of the previous millisecond. That favours the part of
   each pitch period just after the vocal folds close, when the vocal tract rings on
   its own. Poles outside the unit circle (the covariance method doesn't guarantee
   stability) are reflected inside. The autocorrelation fit still decides whether a
   frame is usable (energy, stability, residual). On its own, in the prototype:
   synthetic typical pitch swing 0.040 → 0.023, F1 error 2.9% → 1.6%.
2. **Resonances up to 700 Hz wide** are accepted (was 500 Hz). Weighted LP gives
   some real F2 and F3 poles wider bandwidths: with the 500 Hz limit F3 was more
   than 20% off in 4.3% of the corpus steady states, with 700 Hz in 1.6%. With
   autocorrelation LPC a wider limit made things worse (synthetic worst-10% swing
   0.096 → 0.217), so it only goes with weighted LP.
3. **A flat resampler.** Input is resampled to 10 kHz with a windowed-sinc filter.
   The old one (96 taps, Blackman window, cutoff 4.5 kHz) was already −1.5 dB at
   4 kHz and −6 dB at 4.5 kHz. That shifted upper pole bandwidths and pushed some
   real F2 poles over the 500 Hz limit, which is why the engine got F2 more than 20%
   wrong in 2.7% of steady states while the same LPC in Python, with scipy's
   resampler, did so in 1.2%. The new filter spans 1 ms either side of each output
   sample at every input rate (Kaiser window, β 5, cutoff 5 kHz) and is flat to
   4.5 kHz; it is the filter the prototype used. Formants now also read the same at
   48, 96 and 192 kHz input.

The engine is also faster: 0.82 ms per 50 ms of audio, was 1.09 ms (native
benchmark on a Mac). Pitch is unchanged ([Pitch](#pitch)).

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
- **Vowel templates refitted to the engine's own measurements** (cross-validated on
  halves of the speakers): the vowel effect got worse on the held-out speakers
  (0.053 → 0.058–0.087) and even on the speakers they were fitted to (0.058).
- **More weight on F3** (70% of the F2/F3 share): vowel effect 0.048 → 0.027 and a
  little steadier in noise, but the meter would follow F2, which tongue position
  moves, less. Kept at an equal share for now.
- **Noise subtraction before LPC** (noise spectrum from the quietest frames without
  voice): 20 dB noise ±0.016 → ±0.012 with weighted LP, but measured with each
  recording's noise known in advance. The live engine would need a running
  estimate; not built.
- **Weighted LP with a 2 ms energy window**: vowel effect 0.067, worse than 1 ms.
- **Trimmed means instead of the median** in the meter: less steady in noise.

These were rejected because synthetic voices are cleaner than real ones; every
change had to hold on real speech too.

## Pitch

Unchanged by engine 0.1.3's new resampler: native F0 against the corpus's
steady-state F0 is within 5% for 97% of readings (men 78%, women 95%, children 91%
coverage; 13 gross errors in 1,668, as with engine 0.1.2).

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
| Same melody through the real engine (synthetic voice) | 5.71 / 6.0 | 5.67 / 5.90 |
| Same melody at 110 Hz and at 330 Hz | identical | identical (to 1e-6) |
| Every 17th frame an octave error | unchanged | range −0.01%, movement +0.2% |
| Steady pitch with ±0.25 st frame jitter | level | range 0.25 st, movement 0.7 st/s |
| Rising, falling and level phrase endings | 1 / 1 / 1 | 1 / 1 / 1 |

There are no population marks: fair "typical" values would need natural running
speech, which this corpus does not have, so readings are compared with the
speaker's own earlier sessions. What is said changes the melody, so sessions
reading the same text compare best.

## Compressed recordings

Measured for importing voice memos and other recordings (M4A/AAC, MP3) on
2026-12-10 with engine 0.1.2 and again on 2026-12-13 with engine 0.1.3, meter v3.
The figures below are engine 0.1.3's:
[`validation/compressed-2026-12-13.json`](validation/compressed-2026-12-13.json)
(engine 0.1.2:
[`validation/compressed-2026-12-10.json`](validation/compressed-2026-12-10.json)).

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
| AAC 128 kbps | 0.000 / ±0.002 / 0.004 | 0.1 / 1.7 Hz | 99.9% |
| AAC 96 kbps | 0.000 / ±0.002 / 0.004 | 0.1 / 1.2 Hz | 99.8% |
| AAC 64 kbps | 0.000 / ±0.003 / 0.006 | 0.2 / 1.6 Hz | 99.7% |
| AAC 48 kbps | 0.000 / ±0.004 / 0.007 | 0.2 / 1.9 Hz | 99.4% |
| AAC 32 kbps | −0.001 / ±0.005 / 0.015 | 0.5 / 2.1 Hz | 97.9% |
| HE-AAC 32 kbps | −0.001 / ±0.006 / 0.015 | 0.6 / 2.3 Hz | 97.3% |
| HE-AAC 24 kbps | −0.001 / ±0.008 / 0.025 | 0.7 / 2.5 Hz | 96.4% |
| MP3 128 kbps | 0.000 / ±0.001 / 0.006 | 0.0 / 1.2 Hz | 100.0% |
| MP3 96 kbps | 0.000 / ±0.002 / 0.004 | 0.0 / 1.7 Hz | 100.0% |
| MP3 64 kbps | 0.000 / ±0.003 / 0.009 | 0.2 / 1.8 Hz | 99.6% |
| MP3 48 kbps | 0.000 / ±0.004 / 0.008 | 0.4 / 1.9 Hz | 99.3% |
| MP3 32 kbps | 0.000 / ±0.006 / 0.014 | 0.5 / 1.9 Hz | 98.2% |
| Phone quality (8 kHz, no codec) | −0.002 / ±0.011 / 0.050 | 0.6 / 2.4 Hz | 99.6% |

In the noisy room, 90% of speakers stay within ±0.005 to ±0.009 at 64 kbps and up
(AAC and MP3), and within ±0.009 to ±0.010 at 24–48 kbps. Median shifts stay within
±0.001. For scale, room echo alone moves readings ±0.008 and the noisy room itself
±0.019 (90% of speakers, above). Speaker separation (AUC 0.998 / 0.994 quiet,
0.972 / 0.976 noisy) changes by at most 0.004 at any bit rate, and formant accuracy
(F1/F2/F3 within 10%) by at most 1.2 points in the quiet room and 2.7 in the noisy
one.

- **Pitch** is unaffected in practice: speakers' median pitch moves under 1 Hz for 90%
  of them at every bit rate.
- **At 64 kbps and up**, resonance moves less than half as much as room echo does.
- **At 24–48 kbps** most readings barely move. The largest single shifts in the quiet
  room are a girl's voice at HE-AAC 24 kbps (0.025 brighter) and a man's (0.020
  darker). In the noisy room the largest is 0.036 (a woman at AAC 48 kbps, darker);
  with engine 0.1.2 two women moved by 0.084 and 0.089.
- **Phone quality reads slightly darker**, more so for children: group medians move
  by −0.001 (men), −0.001 (women), −0.005 (boys) and −0.008 (girls), and the largest
  single change is −0.050 (a girl), probably because children's upper formants sit
  near the 4 kHz edge of 8 kHz audio. With engine 0.1.2 girls moved by −0.019 and
  one girl by −0.087.

The app shows a note on an imported session when its file is phone quality (8 kHz
or less) or under 24 kbps, which is below what was measured: resonance may read a
little darker or less steadily, and pitch isn't affected. Android phones decode with
their own AAC and MP3 decoders, which implement the same standards but weren't part
of this measurement.

## Very quiet microphones

Measured on 2026-12-13 with engine 0.1.3, meter v3:
[`validation/quiet-microphone-2026-12-13.json`](validation/quiet-microphone-2026-12-13.json).

A few Android phones deliver their unprocessed microphone at about −70 to −60 dBFS
while you speak, under the engine's −55 dBFS silence gate, so Live hears nothing until
you shout. On those phones Live offers a boost. Once accepted, the system microphone's
samples are multiplied by a fixed gain before they are analysed or recorded. No other
microphone, phone or platform is touched.

**Why a boost leaves readings alone.** Only three thresholds depend on absolute level:
the −55 dBFS silence gate, the matching energy check, and the baseline recording's
−45 dBFS minimum. Pitch, formants, the harmonic checks and the "too noisy" check
compare the voice with itself. The app's local tests confirm that the engine gives the
same pitch and resonance for a voice at −12 and −30 dB. They also confirm that the
boost, which works on 16-bit samples and saturates at full scale, gives the same
readings as raising the samples exactly.

**What a quiet microphone itself costs.** The phone still hands over 16-bit audio, so
at −65 dBFS the voice uses only its lowest levels, and the rounding adds noise. To
measure that, each corpus speaker's 12 words were joined into one take and scaled so
its loudest 200 ms sat at −65 or −72 dBFS. Each take was then rounded to 16 bits as a
phone would deliver it, boosted as the app does (loud end to −40 dBFS, at most +30 dB)
and compared with the same take at its original level.

| Microphone level (loudest 200 ms) | Speaker separation (AUC, per speaker / live 3 s) | Reading vs normal level, 90% of speakers within | Words with a reading | Pitch within 5% |
|---|---|---|---|---|
| Normal | 0.998 / 0.994 | — | 84% | 97.5% |
| −65 dBFS, boosted +25 dB | 0.997 / 0.994 | ±0.005 (bias +0.001) | 84% | 97.5% |
| −72 dBFS, boosted +30 dB | 0.994 / 0.992 | ±0.009 (bias 0.000) | 82% | 97.5% |

That is about what room echo changes. A perfectly clean synthetic voice is no fair test
here: with no background noise its rounding error isn't random, and F3 read about 9%
high at −65 dBFS. Real recordings carry room and microphone noise that randomises
it. The boost hasn't been tried on an affected phone yet.

## Limits

- **F1 at higher pitch remains the weakest measurement**; single frames can be off by
  5–10%. The 3-second median and F1's lower weight limit how much this reaches the
  meter, but large pitch changes can still nudge it (worst 10% of synthetic voices:
  0.069 across 100–300 Hz).
- **Short utterances** may not get a reading: a reading needs 6 frames that fit a
  vowel (single words: 84% clean, 78% in 20 dB noise). Keep talking or hold a vowel.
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
