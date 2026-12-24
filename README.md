<p align="center">
  <img src="assets/app_icons/default.png" alt="Voice Lab logo: a pitch line drawn as a V in trans-flag colours, ending in a white dot" width="112">
</p>

<h1 align="center">Voice Lab</h1>

<p align="center">
  <strong>See what your voice is doing, practise at your own pace, and keep everything on your device.</strong>
</p>

<p align="center">
  <a href="https://apps.apple.com/app/voicelab-trans-voice-training/id6850869473"><img src="https://toolbox.marketingtools.apple.com/api/v2/badges/download-on-the-app-store/black/en-us" alt="Download on the App Store" height="40" align="middle"></a>
  <a href="https://play.google.com/store/apps/details?id=app.voicelab.trainer"><img src="https://play.google.com/intl/en_us/badges/static/images/badges/en_badge_web_generic.png" alt="Get it on Google Play" height="59" align="middle"></a>
  <a href="https://voicelab.site/download/windows"><img src="docs/badges/windows.svg" alt="Download for Windows" height="59" align="middle"></a>
  <a href="https://voicelab.site/download/macos"><img src="docs/badges/macos.svg" alt="Download for macOS" height="59" align="middle"></a>
  <a href="https://voicelab.site/app/"><img src="docs/badges/browser.svg" alt="Open in your browser" height="59" align="middle"></a>
</p>

<p align="center">
  <a href="https://voicelab.site">Website</a> · <a href="https://voicelab.site/faq.html">FAQ</a> · <a href="https://github.com/Fziyen/Voice_Lab/releases/latest">All downloads</a>
</p>

Voice Lab is a private voice-training app built with Flutter for Android, iOS, macOS, Windows and the browser. It shows your **pitch** and **resonance** live while you speak, records practice sessions you can play back with synced graphs, and tracks your progress against a range *you* choose. It was designed with transgender and non-binary people in mind, but it works for anyone exploring their speaking voice.

> Voice Lab is a practice and feedback tool. It is **not** a clinical assessment and it never scores your voice's gender.

[![Voice Lab trailer: See what your voice is doing](docs/screenshots/trailer.jpg)](https://voicelab.site/#tour)

_[Watch the one-minute trailer](https://voicelab.site/#tour) on the website._

| | | |
| :---: | :---: | :---: |
| ![Home screen with practice button, weekly minutes and tools list](docs/screenshots/home-light.png) | ![Practice session with a full-screen live pitch graph](docs/screenshots/practice-recording-light.png) | ![Session results with pitch statistics and time in range](docs/screenshots/results.png) |

---

## Contents

- [Get Voice Lab](#get-voice-lab)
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

## Get Voice Lab

Voice Lab is free, with no ads, no in-app purchases and no account.

| Where | What you need | Get it |
| --- | --- | --- |
| **Browser** | Any recent browser, nothing to install | [voicelab.site/app](https://voicelab.site/app/) |
| **Android** | Android 7.0 or later | [Google Play](https://play.google.com/store/apps/details?id=app.voicelab.trainer), or the APK on the [release page](https://github.com/Fziyen/Voice_Lab/releases/latest) |
| **Windows** | Windows 10 or 11, 64-bit | [Download](https://voicelab.site/download/windows) |
| **macOS** | macOS 12 Monterey or later | [Download](https://voicelab.site/download/macos) |
| **iPhone and iPad** | iOS or iPadOS 15 or later | [App Store](https://apps.apple.com/app/voicelab-trans-voice-training/id6850869473) |

Questions? See the [FAQ](https://voicelab.site/faq.html) or [support](https://voicelab.site/support.html).

### What's different in a browser

The browser version is the same app with the same analysis, and your voice still never leaves your device. A few things work differently:

- **Sessions stay in that browser, on that device.** Clearing the site's data or closing a private window deletes them, and Safari can clear them if you don't open Voice Lab for a while. Voice Lab says so before your first save. To keep a copy, use Back up & restore.
- **One tab at a time.** Your recordings can only be open in one tab.
- **Reminders appear only while Voice Lab is open in a tab**, because browsers can't schedule notifications without a server.
- **Import reads WAV files only**, as on Windows.
- **The encryption key is kept in the browser's storage**, since browsers have no secure key store. That protects less than a phone or computer does.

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
- **Resonance meter**: one darker ↔ brighter reading (0–100) from your formants, compared fairly across vowels, with typical masculine and feminine marks. F1, F2 and F3 and their tracks over time are underneath. Built to follow resonance rather than pitch, and tested on synthetic voices with known formants and on 1,668 human recordings (see [`docs/FORMANT_VALIDATION.md`](docs/FORMANT_VALIDATION.md)).
- **Melody (intonation)**: under the pitch graph, how much your pitch moves rather than how high it is: its range in semitones and how many semitones it travels per second, over the last eight seconds. The same melody reads the same at any pitch.
- **Spectrogram**: your sound from 0 to 5 kHz, with optional formant dots on top.
- **Expand any graph** (pitch, resonance or spectrogram) to full screen while the microphone keeps running.
- **A boost for very quiet phone microphones**: a few Android phones pick you up too quietly for Live to hear you until you shout. When Live hears sound that never gets loud enough, it asks *Can't hear you?* and offers to boost that phone's microphone. Readings come out the same as with a normal microphone (see [`docs/FORMANT_VALIDATION.md`](docs/FORMANT_VALIDATION.md#very-quiet-microphones)), and Settings › Microphone turns the boost off. No other microphone is touched.

### Practice sessions
- **One tap to record.** While you record, the pitch graph fills the whole screen. You can switch to resonance, spectrogram, all graphs, a custom mix, **Reading** mode or a split screen, and recording carries on uninterrupted.
- **A library of passages to read**: the classic Rainbow Passage plus seven written for Voice Lab: ordering at a café, a phone call, introducing yourself, a passage full of questions for rising endings, a short story, mellow voiced sounds for resonance work, and counting and lists as a warm-up. Pick one in the reading options before you record or in Settings → Practice → Practice sessions, or choose *New passage each day* to get a different one each day, the same one all day. Add up to 50 passages of your own, each with a title. Comparisons point out sessions that read different texts.
- **Split screen**: any two of Reading, Pitch, Resonance and Spectrogram, stacked on a phone held upright and side by side on a wider screen. Drag the handle between them to resize, or tap it for **Flip** (swap the two sides) and **Even** (half each). When the passage is one of the two, it starts at the bottom on an upright phone and on the right side by side. Portrait and landscape each remember their own arrangement and sizes. Your first session opens with the passage and the pitch graph.
- **Landscape on phones**: the rotate button in the top bar turns the session sideways and back. When the session ends, the phone turns upright again so the results have room.
- **Results right away**: average, median, lowest and highest pitch, plus **how much of the time you were too low, in your range or too high**, your resonance reading, and your **intonation**: pitch range, movement, and how many phrases ended rising, level or falling. When feminizing, *too high* means above the feminine band (280 Hz), and the time between your range and that gets its own *Above range* tile; when masculinizing, *too low* means below the masculine band (85 Hz), with a *Below range* tile.
- **Playback with synced graphs.** Tap the waveform to jump to a moment, and every graph follows. A compact bar at the bottom holds the time, rewind, Play and forward, and its top edge is the seek line.
- **Every graph goes full screen**, while recording or listening back: tap the expand icon on pitch, resonance or the spectrogram. Recording and playback carry on, and when listening back the playback bar comes along.
- **Save or discard.** Keep the sessions you want, or discard a recording and its audio.
- **Analyse a recording you already have** (History → Import recording, or Share → Voice Lab from Voice Memos, Files or any other app on iPhone and Android): a voice memo or any other recording in M4A (AAC, or Apple Lossless on Apple devices), AAC, MP3 or WAV. A file shared during a recording waits until you finish. It opens like a finished recording, with every graph, playback, Save and export, and an M4A keeps the date it was recorded. Phone-quality or heavily compressed files (8 kHz, or under 24 kbps) get a note that resonance may read a little darker; pitch isn't affected. WAV can be 8/16/24/32-bit PCM or 32/64-bit float, mono to 8 channels, 8–192 kHz. Windows and the browser version import WAV only for now. Imports are stored encrypted like recordings and don't count toward your streak or progress chart.
- Optional session goal (5–30 min).
- **The screen never dozes off mid-practice**: it stays on whenever the microphone is in use or a recording is playing back, then sleeps normally again.

### Daily routine
- **About 5, 8 or 12 minutes, one step at a time** (Home → Daily routine): warm-up, pitch glides along a target line, finding your pitch, resonance work, then a recorded reading that's saved to History.
- **Make it yours** (Settings → Practice → Daily routine, or the adjust button in the routine): choose the length, turn steps off, or add a pitch-match or vowel step. Without the reading, the routine ends after its last step.
- **Or turn it off** on that page: the routine disappears from Home, and *Begin practice* on reminders opens a practice session instead.
- **Worded for you**: the resonance step aims brighter, darker or explores both, following your voice direction, and the pitch steps use your target range. While you find your pitch, it shows how much of your voice is in your range.
- **Live feedback on every step**, a timer that runs only while the microphone listens, and *Next step* or *Skip* whenever you like. It counts toward your streak, and Home marks it done for the day.

### Exercises
- **Pitch match**: hear a reference tone, then hum or sing it back. It shows how far off you are in cents and counts a match when you hold within tolerance for one second.
- **Melody** (Live → Melody, or Home): a target pitch line scrolls toward a marker and you follow it with your voice: rising and falling slides, a siren, a short tune of steps, and spoken questions and statements. Afterwards it shows how much of the time you stayed on the line and whether you tended to be high or low. Choose the start note (it begins at the bottom of your range) and how wide the line is, and press *Listen* to hear the line first. Nothing is saved.
- **Guided vowels**: hold a vowel and explore your resonance on it, which is the fair way to compare formants.
- **Reference recordings**: keep private recordings of your vowels to compare against later.

### Progress
- **Daily streak** behind the flame button at the top of Home: tap it for a streak calendar (current and best streak, practised days by month). The flame turns orange once you've practised today, and stays grey with your streak's number until then. A day counts as soon as you turn on the microphone and speak, in any tool: live analysis, the exercises, the routine or a recording, saved or not. Weekly minutes on Home come from recordings and the routine.
- **History**: median pitch per session with the lowest–highest spread and your target band, your pitch range per session (**Intonation**), or your resonance reading per session (**Resonance**, with typical masculine and feminine marks; hide it in Settings → Graphs), plus export to a zip (WAV + JSON). Older sessions get intonation and a current-meter resonance reading from their stored analysis, without re-analysing the audio.
- **Find sessions**: search session names and notes (a matching note shows on the card), filter to starred sessions, readings, imports or drafts, and star the sessions you want to come back to. The list is grouped by month, 30 sessions at a time.
- **Month by month**: once you have practised in two calendar months, History shows days practised, practice time and sessions for each month, with its median pitch and time in your range. Tap a month to compare it with the latest earlier month that has sessions.
- **Compared with your start**: your first week against your last seven days (or your first session against your latest), for median pitch, time in your range, pitch range, movement and resonance. It describes the change (*higher*, *wider*, *brighter*), never judges it.
- **Fair comparisons**: each new recording remembers how it was made (the kind of device, the microphone chosen or connected, and which text was on screen, kept as fingerprints rather than names). Both comparisons point out when sessions were recorded differently, because that can change the numbers too. iPhone and iPad don't say which microphone is in use, so there only the device and text are checked.
- **Listen side by side**: play an earlier session and a recent one, and switch between them at the same point to hear the difference on the same words. Once a week, Home suggests it with a session from this week and one from about a month earlier (turn this off in Settings → Practice → Weekly listen-back).
- **Back up & restore** (Settings → Recordings & privacy): one file with all your saved sessions, reference recordings and practice days, encrypted with a passphrase you choose, to keep on a computer or cloud drive. Restore it on a new device or after a reinstall; anything already there is kept.

### Practice reminders
- **As many reminder times as you like**, each on its own days: every day, weekdays, weekends or any mix.
- **Add several at once**, for example every two hours from 9:00 to 21:00 on weekdays.
- **Your own words**: write a message for any reminder, or use the gentle built-in ones.
- **Skip days you've already practised** (optional), switch single times on and off, and send a test notification.
- **Two buttons on every reminder**: *Remind me later* snoozes it (15 minutes by default, 5 minutes to 1 hour in Settings) without opening the app, and *Begin practice* opens the daily routine or a practice session, as you choose.
- Tapping a reminder opens Home. Everything is scheduled on your device and keeps working after a restart. In a browser, reminders appear only while Voice Lab is open in a tab.

### Made for wide screens too
On a computer, a tablet or a wide browser window:
- **Live fills the window**: pitch and the spectrogram on the left, resonance on the right, with the graphs using all the height there is. Guided vowels does the same, and Melody gets a taller line.
- **History in two columns**, with *Compared with your start* and the monthly summary side by side.
- **Results and playback** put their graphs next to each other.
- **Navigation moves to a rail at the side**, and a short window scrolls instead of squeezing the graphs.

### Comfortable to use
- Light, a deep **Dark** theme and **AMOLED black** (pure #000000, so OLED pixels switch off). It follows your system by default, with high-contrast support.
- **Choose your app icon** on Android, iPhone and iPad, in Settings → Appearance: the trans flag icon on a dark tile (default) or a white one, or plain dark or light versions.
- Keyboard navigation on desktop and screen-reader labels throughout.
- Works with large text, narrow phones, landscape, tablets and wide desktop windows.

---

## Screenshots

### Getting started

| Welcome | Your voice direction | Reminders |
| :---: | :---: | :---: |
| ![Animated welcome screen with the trans-flag V logo](docs/screenshots/onboarding-welcome.png) | ![Choosing feminizing, masculinizing, androgynous or just exploring](docs/screenshots/onboarding-direction.png) | ![Picking reminder times and days during setup](docs/screenshots/onboarding-reminders.png) |

### Home and live analysis

| Home (light) | Home (dark) | Live analysis |
| :---: | :---: | :---: |
| ![Home, light theme](docs/screenshots/home-light.png) | ![Home, dark theme](docs/screenshots/home-dark.png) | ![Live pitch and resonance while speaking](docs/screenshots/live-light.png) |

**Desktop live analysis**

![Desktop live analysis in dark mode with pitch, resonance and spectrogram](docs/screenshots/desktop-live-dark.png)

### Practice sessions

| Recording: full-screen pitch | Choosing a view | Reading mode |
| :---: | :---: | :---: |
| ![Full-screen pitch graph while recording](docs/screenshots/practice-recording-dark.png) | ![Display menu with the graph views, Reading and the split-screen pairs](docs/screenshots/display-menu.png) | ![Reading passage while recording](docs/screenshots/reading.png) |

| Split screen | Results | Pitch match |
| :---: | :---: | :---: |
| ![Live pitch graph above the reading passage, with the handle between them](docs/screenshots/split.png) | ![Results with too low, in range and too high percentages](docs/screenshots/results.png) | ![Pitch match exercise](docs/screenshots/pitch-match.png) |

### Settings

<img src="docs/screenshots/settings.png" alt="Settings with pitch range and practice options" width="290">

### Progress and history

![Desktop history with median pitch per session and saved sessions](docs/screenshots/desktop-history.png)

_Screenshots are rendered from the real app with a synthetic voice analysed by the real engine and demo sessions (no microphone or human audio)._

---

## Privacy

- **Everything is processed on your device.** No accounts, no analytics, no uploads.
- **The microphone is only on when you press Start.** It stops when you leave the screen or switch apps.
- **Live analysis is never saved.** Practice recordings stay on your device until you discard or delete them.
- **Recordings are encrypted on the device.** Audio, measurements, names and notes are stored with XChaCha20-Poly1305 under a key kept in the system's secure store (Android Keystore, Apple Keychain or Windows Credential Manager), never backed up. A browser has no such store, so there the key is kept in the browser's own storage. They're decrypted only while the app uses them; exports you choose are plain files, and backups you choose are encrypted with your own passphrase (Argon2id). Details: [`docs/SESSION_STORAGE.md`](docs/SESSION_STORAGE.md).
- The streak log stores only *when* you practised and *for how long*, never audio or measurements.
- Practice reminders are off until you turn them on, and are scheduled by your device's own notification system (in a browser, by the open tab).
- The website and the browser version use no cookies, analytics or third-party scripts.
- A one-time local-audio agreement explains all of this before the first recording.

The full text is in the [privacy policy](docs/PRIVACY_POLICY.md).

---

## Getting started

### Requirements

- [Flutter](https://docs.flutter.dev/get-started/install) **3.50** or newer, which includes Dart 3.14 (Voice Lab is built with 3.50.3)
- A C toolchain for the native code (Xcode on macOS/iOS, Android NDK via Android Studio, Visual Studio with C++ on Windows). It's built automatically by Dart build hooks. The browser version needs none: the same C code is in the repository as ready-made WebAssembly.
- A microphone, and microphone permission when the app asks

### Run it

```bash
flutter pub get
```

```bash
flutter run -d macos
```

Swap `macos` for `windows`, `ios`, `android`, `chrome` or a device ID from `flutter devices`.

### Build a release

```bash
flutter build macos
```

The same works with `windows`, `ios` and `apk`/`appbundle`. For the browser:

```bash
flutter build web --wasm --no-web-resources-cdn
```

That makes a WebAssembly build with a JavaScript one for browsers that need it, and puts Flutter's engine and every font in the build instead of loading them from Google's servers. The fonts for emoji, symbols and other scripts are in `web/fallback_fonts/`, and a visitor only downloads the ones their text needs. Add `--base-href /app/` if it's served from a folder, as on voicelab.site.

The Mac and Windows downloads are installers, made from those builds:

- **macOS:** [`macos/installer/build_dmg.sh`](macos/installer/build_dmg.sh) makes a disk image with the app signed and notarized by Apple. It needs Xcode signed in to the Apple Developer account. Add `--unsigned` to try it without one.
- **Windows:** [`windows/installer/build_msi.ps1`](windows/installer/build_msi.ps1) makes an `.msi`, and needs the .NET SDK. GitHub also builds and tests it on a Windows machine whenever the version changes: see [Actions](https://github.com/Fziyen/Voice_Lab/actions/workflows/windows-installer.yml).

Both apps can update themselves, with [Sparkle](https://sparkle-project.org) on the Mac and [WinSparkle](https://winsparkle.org) on Windows. They read the list of versions in [`website/updates`](website/updates), and only go online once you agree to it or check for updates yourself.

If you change any C code, rebuild the browser's copy of it with [`wasm/build.sh`](wasm/build.sh), which needs `wasm-ld` (`brew install lld`).

---

## Running the checks

```bash
flutter analyze
```

The test suites and developer tools are kept on the maintainer's machine and aren't part of this repository.

---

## Project layout

```
lib/
├── app/                    # Shell, theme, logo, wide layouts, shared widgets (LabSelect, cards…)
├── core/
│   ├── audio/              # Microphone capture adapter, PCM buffering, playback
│   ├── backup/             # Passphrase-encrypted backup file
│   ├── dsp/                # Background isolate that runs the native analysis
│   ├── models/             # Preferences, analysis frames, quality gates
│   ├── platform/           # App icon switching, files shared from other apps, browser start-up
│   ├── security/           # Recording encryption and its key
│   └── storage/            # Preferences store
└── features/
    ├── home/               # Greeting, weekly minutes + streak, tools
    ├── live_analysis/      # Live screen, pitch / formant / spectrogram charts
    ├── practice_sessions/  # Recording, split screen, analysis, results, replay, practice log
    ├── routine/            # Daily routine and its settings
    ├── reminders/          # Practice reminder settings, scheduling and screen
    ├── pitch_match/        # Reference tone + matching
    ├── melody/             # Follow-the-line exercises, scoring and the Listen tone
    ├── guided_vowels/      # Vowel resonance exploration
    ├── reference_samples/  # Private vowel reference recordings
    ├── history/            # Progress chart, session list, export
    ├── onboarding/         # Introduction, goals, local-audio agreement
    └── settings/           # Range, appearance, storage
packages/voice_dsp/         # Shared C DSP engine (C ABI v1) + Dart FFI bindings
packages/voice_vault/       # Encrypted storage (Monocypher) for recordings
packages/voice_decode/      # Reads M4A, AAC and MP3 with the system's own decoders
packages/voice_io/          # Files and isolates on every platform, with browser versions
wasm/                       # Builds the C code to WebAssembly for the browser
web/                        # Browser app shell, reminders service worker and fallback fonts
website/                    # voicelab.site, with the built browser version in website/app/
tool/icon/                  # Draws the logo and every app icon
docs/                       # Specification, research, validation reports, screenshots
```

---

## How the analysis works

1. **Capture**: microphone PCM arrives through an interchangeable capture adapter and is buffered, with gaps detected rather than hidden.
2. **Analyse**: a background isolate feeds 10 ms slices to the shared **C engine** (`packages/voice_dsp`):
   - **Pitch (F0)**: YIN with alias rejection, about 49 frames per second, 65–600 Hz.
   - **Formants**: F1–F3 from the poles of a pitch-adaptive weighted LPC model, which favours the moment the vocal folds close so harmonics pull the formants less, only on voice-like frames.
   - **Resonance**: each formant triple is matched to one of 12 vowel patterns and the meter shows how far your formants sit above or below it, over the last 3 s. F1 counts less, and less still at higher pitch, because pitch affects it most; frames that fit no vowel are left out.
   - **Spectrum**: Hann-windowed STFT for the spectrogram.
   - In a browser, the same engine runs as WebAssembly on the page itself and gives the same readings.
3. **Smooth**: the pitch line needs two agreeing frames to start, then gets a three-frame median and light smoothing. Big jumps need confirming. The line breaks at real pauses instead of joining across silence.
4. **Display**: graphs scroll on a shared display clock and use the same scales, axis numbers and styling everywhere. Readouts update about twice a second so they stay readable.
5. **Practice recordings** are written to disk as you go, analysed when you stop, and stored as compact sidecar files. Replay reads only the eight-second window it needs.

More detail: [`docs/FORMANT_VALIDATION.md`](docs/FORMANT_VALIDATION.md) · [`docs/SESSION_STORAGE.md`](docs/SESSION_STORAGE.md).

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
| [`docs/FORMANT_VALIDATION.md`](docs/FORMANT_VALIDATION.md) | How pitch, formants and the resonance meter were validated: synthetic voices with known formants, pitch- and formant-shifted real voices, and human speech |
| [`docs/RESONANCE_RESEARCH.md`](docs/RESONANCE_RESEARCH.md) | Background on formants and their limits |
| [`docs/SESSION_STORAGE.md`](docs/SESSION_STORAGE.md) | How practice recordings and their analysis are stored on the device |
| [`docs/PRIVACY_POLICY.md`](docs/PRIVACY_POLICY.md) | Privacy policy (also in the app under Settings); this page is the published policy |
| [`packages/voice_dsp`](packages/voice_dsp/README.md) | The C analysis engine and its Dart interface |
| [`packages/voice_vault`](packages/voice_vault/README.md) | The encrypted file format for recordings and backups |
| [`packages/voice_decode`](packages/voice_decode/README.md) | Which compressed audio files each platform can import |

---

## Status

Voice Lab is under active development.

- ✅ Out now on the App Store and Google Play, for Windows and macOS, and in the browser.
- ✅ 636 Flutter tests pass, analysis is clean, and the native DSP tests pass under sanitizers.
- ✅ Formants and the resonance meter are validated against synthetic voices with exactly known formants (median error F1 3%, F2 and F3 under 1%) and on 1,668 human recordings of men, women and children; pitch is within 5% for 97% of readings ([details](docs/FORMANT_VALIDATION.md)).
- ✅ The resonance meter follows resonance rather than pitch: on synthetic voices, changing pitch alone across 100–300 Hz moves a reading by 0.042 typically (the meter spans 0.45), and on real voices raised 7 semitones by 0.009 on average.
- ✅ Tested under simulated phone-microphone, room-echo and background-noise conditions: phone and room barely change readings; in heavy noise resonance says "too noisy" rather than guessing, while pitch keeps working. A very quiet phone microphone, boosted, reads within ±0.005 of a normal one.

## License

Copyright © 2026 Lena Fziyen. Released under the [MIT License with the Commons Clause](LICENSE).

**You may** use Voice Lab for anything, including at work or in a business, and copy it, change it, fork it and share your version for free.

**You may not** sell Voice Lab or a version of it: you can't charge for copies, for access, or for hosting or support of a product whose value comes entirely or mostly from Voice Lab.

When you share it, keep the [`LICENSE`](LICENSE) file (copyright notice and Commons Clause) with it.
