# Voice Lab

**See what your voice is doing, practise at your own pace, and keep everything on your device.**

Voice Lab is a private voice-training app built with Flutter for Android, iOS and macOS, with Windows planned. It shows your **pitch** and **resonance** live while you speak, records practice sessions you can play back with synced graphs, and tracks your progress against a range *you* choose. It was designed with transgender and non-binary people in mind, but it works for anyone exploring their speaking voice.

> Voice Lab is a practice and feedback tool. It is **not** a clinical assessment and it never scores your voice's gender.

| | | |
| :---: | :---: | :---: |
| ![Home screen with practice button, weekly minutes and tools list](docs/screenshots/home-light.png) | ![Practice session with a full-screen live pitch graph](docs/screenshots/practice-recording-light.png) | ![Session results with pitch statistics and time in range](docs/screenshots/results.png) |

---

## Contents

- [Features](#features)
- [Screenshots](#screenshots)
- [Privacy](#privacy)
- [Getting started](#getting-started)
- [Running the checks](#running-the-checks)
- [Project layout](#project-layout)
- [How the analysis works](#how-the-analysis-works)
- [What the numbers mean (and don't)](#what-the-numbers-mean-and-dont)
- [Documentation](#documentation)
- [Status](#status)

---

## Features

### A friendly first run
- **Asks which way your voice is heading** (feminizing, masculinizing, androgynous or just exploring) and sets a matching starting range you can change any time.
- **A short animated tour** of live pitch, practice results and your streak, using *your* range in the pictures.
- **Privacy in plain words**, then the one-time local-audio agreement and microphone permission.
- **Optional practice reminders**: pick morning, midday, evening, night or your own times, and the days.

### Live analysis
- **Pitch**: a large live readout (Hz plus the nearest note) and an eight-second pitch graph with a dot for every detected pitch, joined by a line. It shows whether you're below, in or above your range.
- **Graphs that use the whole screen**: in practice and expanded views the pitch graph runs edge to edge, with faint Hz labels inside it and a line every 50 Hz (25 or 100 Hz in Settings). Small graphs use a line every 100 Hz.
- **Bands that stop**: the feminine guide ends around 280 Hz and the masculine guide starts around 85 Hz; pitches beyond them aren't labelled as either.
- **Resonance meter**: one darker ↔ brighter reading (0–100) from your formants, compared fairly across vowels, with typical masculine and feminine marks. F1, F2 and F3 and their tracks over time are underneath. Tested on 1,668 human recordings (see [`docs/FORMANT_VALIDATION.md`](docs/FORMANT_VALIDATION.md)).
- **Spectrogram**: your sound from 0 to 5 kHz, with optional formant dots on top.
- **Expand any graph** (pitch, resonance or spectrogram) to full screen while the microphone keeps running.

### Practice sessions
- **One tap to record.** While you record, the pitch graph fills the whole screen. You can switch to resonance, spectrogram, all graphs, a custom mix or **Reading** mode with a built-in passage, and recording carries on uninterrupted.
- **Results right away**: average, median, lowest and highest pitch, plus **how much of the time you were too low, in your range or too high**.
- **Playback with synced graphs.** Tap the waveform to jump to a moment, and every graph follows.
- **Every graph goes full screen**, while recording or listening back: tap the expand icon on pitch, resonance or the spectrogram. Recording and playback carry on.
- **Save or discard.** Keep the sessions you want, or discard a recording and its audio.
- Optional session goal (5–30 min).
- **The screen never dozes off mid-practice**: it stays on whenever the microphone is in use or a recording is playing back, then sleeps normally again.

### Exercises
- **Pitch match**: hear a reference tone, then hum or sing it back. It shows how far off you are in cents and counts a match when you hold within tolerance for one second.
- **Guided vowels**: hold a vowel and explore your resonance on it, which is the fair way to compare formants.
- **Reference recordings**: keep private recordings of your vowels to compare against later.

### Progress
- **Daily streak** behind the flame button at the top of Home: tap it for a streak calendar (current and best streak, practised days by month). Weekly minutes are on Home. *Every* recording counts, whether you save it or not.
- **History**: median pitch per session with the lowest–highest spread and your target band, plus export to a zip (WAV + JSON).

### Practice reminders
- **As many reminder times as you like**, each on its own days: every day, weekdays, weekends or any mix.
- **Add several at once**, for example every two hours from 9:00 to 21:00 on weekdays.
- **Your own words**: write a message for any reminder, or use the gentle built-in ones.
- **Skip days you've already practised** (optional), switch single times on and off, and send a test notification.
- **Two buttons on every reminder**: *Remind me later* snoozes it (15 minutes by default, 5 minutes to 1 hour in Settings) without opening the app, and *Begin practice* takes you straight to a practice session.
- Tapping a reminder opens Practice. Everything is scheduled on your device and keeps working after a restart.

### Comfortable to use
- Light, a deep **Dark** theme and **AMOLED black** (pure #000000, so OLED pixels switch off). It follows your system by default, with high-contrast support.
- **Choose your app icon** in Settings → Appearance: the trans flag icon (default), or plain dark or light versions.
- Keyboard navigation on desktop and screen-reader labels throughout.
- Works with large text, narrow phones, landscape and wide desktop windows.

---

## Screenshots

### Getting started

| Welcome | Your voice direction | Reminders |
| :---: | :---: | :---: |
| ![Animated welcome screen with the trans-flag sound-wave logo](docs/screenshots/onboarding-welcome.png) | ![Choosing feminizing, masculinizing, androgynous or just exploring](docs/screenshots/onboarding-direction.png) | ![Picking reminder times and days during setup](docs/screenshots/onboarding-reminders.png) |

### Home and live analysis

| Home (light) | Home (dark) | Live analysis |
| :---: | :---: | :---: |
| ![Home, light theme](docs/screenshots/home-light.png) | ![Home, dark theme](docs/screenshots/home-dark.png) | ![Live pitch and resonance](docs/screenshots/live-light.png) |

**Desktop live analysis**

![Desktop live analysis in dark mode with pitch, resonance and spectrogram](docs/screenshots/desktop-live-dark.png)

### Practice sessions

| Recording: full-screen pitch | Choosing a view | Reading mode |
| :---: | :---: | :---: |
| ![Full-screen pitch graph while recording](docs/screenshots/practice-recording-dark.png) | ![Display menu opening below its field](docs/screenshots/display-menu.png) | ![Reading passage while recording](docs/screenshots/reading.png) |

| Results | Pitch match | Settings |
| :---: | :---: | :---: |
| ![Results with too low, in range and too high percentages](docs/screenshots/results.png) | ![Pitch match exercise](docs/screenshots/pitch-match.png) | ![Settings with pitch range and theme](docs/screenshots/settings.png) |

### Progress and history

![Desktop history with median pitch per session and saved sessions](docs/screenshots/desktop-history.png)

_Screenshots are rendered from the real app widgets with a synthetic test voice (no microphone or human audio), using `tool/redesign_preview_test.dart` and `tool/session_preview_test.dart`._

---

## Privacy

- **Everything is processed on your device.** No accounts, no analytics, no uploads.
- **The microphone is only on when you press Start.** It stops when you leave the screen or switch apps.
- **Live analysis is never saved.** Practice recordings stay on your device until you discard or delete them.
- The streak log stores only *when* you practised and *for how long*, never audio or measurements.
- Practice reminders are off until you turn them on, and are scheduled by your device's own notification system.
- A one-time local-audio agreement explains all of this before the first recording.

See [`docs/PRIVACY_AUDIT.md`](docs/PRIVACY_AUDIT.md) for the full review.

---

## Getting started

### Requirements

- [Flutter](https://docs.flutter.dev/get-started/install) with Dart **3.11** or newer
- A C toolchain for the native DSP engine (Xcode on macOS/iOS, Android NDK via Android Studio, Visual Studio with C++ on Windows). It's built automatically by a Dart build hook.
- A microphone, and microphone permission when the app asks

### Run it

```bash
flutter pub get
```

```bash
flutter run -d macos
```

Swap `macos` for `ios`, `android` or a device ID from `flutter devices`.

### Build a release

```bash
flutter build macos
```

The same works with `ios` and `apk`/`appbundle` (Windows: `windows`, not yet verified).

---

## Running the checks

| What | Command |
| --- | --- |
| Static analysis | `flutter analyze` |
| App tests (widget, unit, layout, accessibility) | `flutter test` |
| Native DSP tests (ASan/UBSan) | `./tool/test_native.sh` |
| Everything above + DSP package tests + Python tools | `./tool/check.sh` |
| Re-render the screenshots | see below |

Re-rendering screenshots (SDK fonts make text render properly in tests):

```bash
VOICE_LAB_FONT_DIR="$(dirname "$(which flutter)")/cache/artifacts/material_fonts" flutter test tool/redesign_preview_test.dart
```

```bash
VOICE_LAB_FONT_DIR="$(dirname "$(which flutter)")/cache/artifacts/material_fonts" flutter test tool/session_preview_test.dart
```

Output goes to `build/redesign-preview/` and `build/m6-previews/`.

---

## Project layout

```
lib/
├── app/                    # Shell, theme, design tokens, shared widgets (LabSelect, cards…)
├── core/
│   ├── audio/              # Microphone capture adapter, PCM buffering, playback
│   ├── dsp/                # Background isolate that runs the native analysis
│   ├── models/             # Preferences, analysis frames, quality gates
│   └── storage/            # Preferences store
└── features/
    ├── home/               # Greeting, weekly minutes + streak, tools
    ├── live_analysis/      # Live screen, pitch / formant / spectrogram charts
    ├── practice/           # Practice hub
    ├── practice_sessions/  # Recording, analysis, results, replay, practice log
    ├── reminders/          # Practice reminder settings, scheduling and screen
    ├── pitch_match/        # Reference tone + matching
    ├── guided_vowels/      # Vowel resonance exploration
    ├── reference_samples/  # Private vowel reference recordings
    ├── history/            # Progress chart, session list, export
    ├── onboarding/         # Introduction, goals, local-audio agreement
    └── settings/           # Range, appearance, storage
packages/voice_dsp/         # Shared C DSP engine (C ABI v1) + Dart FFI bindings
test/                       # Flutter tests
integration_test/           # On-device microphone / session smoke tests
tool/                       # Checks, previews, benchmarks, validation scripts
docs/                       # Specification, research, validation reports, screenshots
```

---

## How the analysis works

1. **Capture**: microphone PCM arrives through an interchangeable capture adapter and is buffered, with gaps detected rather than hidden.
2. **Analyse**: a background isolate feeds 10 ms slices to the shared **C engine** (`packages/voice_dsp`):
   - **Pitch (F0)**: YIN with alias rejection, about 49 frames per second, 65–600 Hz.
   - **Formants**: F1–F3 from the poles of a pitch-adaptive LPC model, only on voice-like frames.
   - **Resonance**: each formant triple is matched to the closest of 12 vowel patterns; the meter shows how far your formants sit above or below it (median of the last 3 s).
   - **Spectrum**: Hann-windowed STFT for the spectrogram.
3. **Smooth**: the pitch line needs two agreeing frames to start, then gets a three-frame median and light smoothing. Big jumps need confirming. The line breaks at real pauses instead of joining across silence.
4. **Display**: graphs scroll on a shared display clock and use the same scales, axis numbers and styling everywhere. Readouts update about twice a second so they stay readable.
5. **Practice recordings** are written to disk as you go, analysed when you stop, and stored as compact sidecar files. Replay reads only the eight-second window it needs.

More detail: [`docs/architecture.md`](docs/architecture.md) · [`docs/dsp-validation.md`](docs/dsp-validation.md) · [`docs/SESSION_STORAGE.md`](docs/SESSION_STORAGE.md).

---

## What the numbers mean (and don't)

- **Pitch** is how fast your vocal folds vibrate. It's one part of how a voice is heard, not the whole picture.
- **Pitch ranges and bands** (lower / middle / higher, or "your target") are editable practice guides. They describe frequency, **not gender or identity**.
- **Resonance** describes how bright or dark the sound is. The meter adjusts for which vowel you say, but your microphone and room still matter, so compare readings made the same way. The typical marks are adult averages from a research study, not targets.
- **Missing values are left blank on purpose.** Silence, clipping, noise or uncertain estimates are never filled in with a guess.
- If an exercise feels uncomfortable, stop. Never force or strain your voice.

---

## Documentation

| Document | What's inside |
| --- | --- |
| [`docs/PRODUCT_SPEC.md`](docs/PRODUCT_SPEC.md) | The full product specification and decisions (source of truth for development) |
| [`DEVELOPMENT_STATUS.md`](DEVELOPMENT_STATUS.md) | Change log, verification results and open issues |
| [`docs/ACCESSIBILITY.md`](docs/ACCESSIBILITY.md) | Accessibility approach and checks |
| [`docs/PRACTICE_SESSIONS.md`](docs/PRACTICE_SESSIONS.md) | Recording, analysis and replay design |
| [`docs/FORMANT_VALIDATION.md`](docs/FORMANT_VALIDATION.md) | How formants and the resonance meter were validated on human speech |
| [`docs/RESONANCE_RESEARCH.md`](docs/RESONANCE_RESEARCH.md) | Background on formants and their limits |
| [`docs/PLATFORM_COMPATIBILITY.md`](docs/PLATFORM_COMPATIBILITY.md) | Per-platform build and microphone status |
| [`docs/RELEASING.md`](docs/RELEASING.md) | Step-by-step App Store and Google Play release guide |
| [`docs/store/STORE_LISTING.md`](docs/store/STORE_LISTING.md) | Store text, screenshots and privacy-form answers |
| [`docs/PRIVACY_POLICY.md`](docs/PRIVACY_POLICY.md) | Privacy policy (also in the app under Settings) |
| [`CODEX_START_PROMPT.md`](CODEX_START_PROMPT.md) | Entry point for new contributors and coding agents |

---

## Status

Voice Lab is under active development.

- ✅ 264 Flutter tests pass, analysis is clean, and the native DSP tests pass under sanitizers.
- ✅ Release-ready configuration for the App Store and Google Play (`dev.fziyen.voicelab`). Release Android App Bundle and iOS release builds verified; see [`docs/RELEASING.md`](docs/RELEASING.md) for the signing and upload steps.
- ⏳ Windows is a target but hasn't been built yet (it needs a Windows host with Visual Studio C++).
- ✅ Pitch, formants and the resonance meter are validated on 1,668 human recordings of men, women and children: pitch 97% within 5%, formants 90–98% within 10% of hand-checked values ([details](docs/FORMANT_VALIDATION.md)).
- ✅ Tested under simulated phone-microphone, room-echo and background-noise conditions: phone and room barely change readings; in heavy noise resonance says "too noisy" rather than guessing, while pitch keeps working.

## License

Copyright © 2026 Lena Fziyen. Released under the [MIT License with the Commons Clause](LICENSE).

**You may** use Voice Lab for anything, including at work or in a business, and copy it, change it, fork it and share your version for free.

**You may not** sell Voice Lab or a version of it: you can't charge for copies, for access, or for hosting or support of a product whose value comes entirely or mostly from Voice Lab.

When you share it, keep the [`LICENSE`](LICENSE) file (copyright notice and Commons Clause) with it.
