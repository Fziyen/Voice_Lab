# Local practice storage contract — schema 1

Root: application-support `practice_sessions/{drafts|saved}/{session-id}`.

## Imported recordings

History → Import recording decodes a WAV, M4A (AAC or ALAC), AAC (ADTS) or MP3
file on a worker isolate into the same sealed PCM16 segments a recording uses,
then runs the normal analysis. The file's first 12 bytes pick the reader, not
its name:

- **RIFF/WAVE** files use the app's own reader: PCM 8/16/24/32-bit, IEEE float
  32/64-bit, or WAVE_FORMAT_EXTENSIBLE carrying either; 1–8 channels;
  8–192 kHz. A WAV it can't read (compressed inside, RF64) goes to the system
  decoder where there is one.
- **Anything else** goes to the system decoder in
  [`packages/voice_decode`](../packages/voice_decode/README.md): ExtAudioFile
  on iOS and macOS, MediaExtractor and MediaCodec on Android (no Apple Lossless
  on most phones). Windows and browsers have none yet, so they import WAV only.

Rates below 10 kHz are linearly upsampled to 16 kHz for the analysis engine.
The session is marked `"source": "import"`, gets the file's name, is excluded
from the streak and progress chart, and can be saved, exported or discarded
like a recording. Its `created` time is the creation time in an MP4/M4A movie
header (`moov/mvhd`) when that falls between 2001 and tomorrow; otherwise it's
the time of the import. Imports also record what the file held:

```json
"import_source": {"format": "aac", "rate": 44100, "kbps": 64}
```

`format` is wav, aac, mp3, alac, flac, pcm or other; `rate` is the file's own
rate before upsampling; `kbps` (compressed files only) is the file size divided
by the duration. Results show a note when `rate` ≤ 8000 or `kbps` < 24, the
limits from the measurement in
[FORMANT_VALIDATION.md](FORMANT_VALIDATION.md#compressed-recordings). Sessions
without the key are recordings, or imports made before it was added, and get
no note.

The source file is never modified; on failure or Cancel the partial draft is
deleted. A file damaged partway keeps the audio decoded before the damage. On
phones the picker's cache copy is cleared after the import.

**Shared files** (Share → Voice Lab, Open in) arrive as copies the app owns:
iOS puts them in `Documents/Inbox`; Android's `ShareActivity` copies the
content URI to `<cache>/incoming/<time>-<n>/<name>` (content URIs only, never
file paths). The native side keeps a list until Dart collects it on the
`voice_lab/incoming` channel (`take`; `incoming` says more arrived), and the
shell imports one file at a time once no session, routine or reference
screen is open. Each copy is deleted after its import, whatever the outcome;
at launch, copies older than an hour that nothing is waiting for are deleted.

## Encryption at rest

Every file below is stored **sealed** (encrypted) with the format in
[`packages/voice_vault`](../packages/voice_vault/README.md): XChaCha20-Poly1305
in 16 KiB chunks with a per-file key derived from the recording key. The layouts
described here are the decrypted contents. Reference samples
(`voice_lab_reference_samples/`) are sealed the same way.

- **Recording key**: 256 random bits created on first launch and kept in the OS
  key store (Android Keystore-wrapped storage, Apple Keychain "this device only,
  after first unlock", or the desktop secret store; browsers have none, see
  [In a browser](#in-a-browser)). Never backed up or synced;
  held in memory only while the app runs. Storage code fails closed without it.
- **While recording**, audio is sealed chunk by chunk as it arrives; no
  unencrypted audio is written. A crash loses at most the last unsealed chunk
  (about 0.17 s at 48 kHz mono).
- **Reading** (analysis, graphs, waveform, export) decrypts only the chunks it
  needs, in memory. **Playback** decrypts a segment to a temporary WAV in the
  app's private cache for the OS player; it is deleted when replay moves on or
  closes, and the folder is cleared at every launch.
- **Export** decrypts into the zip the user asked for; the export is plain.
- **Older versions' plain files** are encrypted at launch: each is sealed to a
  temporary copy, verified byte for byte, then renamed over the original. Failed
  files stay unchanged and are retried. Readers accept both while this happens.
- **Lost key**: a recording sealed with a key this device no longer has is
  listed as undecryptable and can be deleted; it is never misread.
- **Limits**: protects files copied off the device (rooted phones, forensic
  extraction, malware with file access, a stolen computer's disk). It does not
  protect against someone using the unlocked device and opening the app, and
  replacing a plain file on flash storage does not guarantee the old blocks are
  physically erased.
Identifiers and segment basenames are constrained; manifests cannot supply
arbitrary relative/absolute audio paths. There is no recording duration limit.

- `session.json`: date/name/notes, delivered PCM rate/channels, ordered WAV frame
  counts and continuity-reset markers, frozen pitch boundaries/version, engine
  identity/settings, interruption text and completed summary. The summary's
  `resonance_meter` says which meter made `resonance_shift` (currently 3).
  `starred: true` marks a session starred in History (from 1.4.0; absent
  otherwise).
  Saved sessions analysed by an earlier version are brought up to date once,
  in the background, from their own `acoustics.bin`, through the same rules
  as a fresh analysis and without re-analysing the audio: `intonation` is
  added, and `resonance_shift` / `resonance_frames` are worked out again with
  the current meter. Trends only use readings from the current meter.
- `session.json` → `setup` (recordings from 1.2.5 on; absent for imports and
  older sessions): how the session was recorded, so comparisons can say when
  two sessions were recorded differently. `platform` is the operating system;
  `input` is `"default"` (the system's microphone) or a fingerprint of the
  chosen microphone's name; `inputs` is a fingerprint of the names of every
  microphone connected at the start; `passage` is `"default"` (the Rainbow
  Passage), `"builtin:<id>"` for another built-in passage (from 1.4.0, for
  example `"builtin:cafe"`), a fingerprint of your own text, or absent if no
  passage was on screen while recording. A fingerprint is the first 12 hex digits of the
  SHA-256 of the trimmed text, so session files (and backups, which include
  them) hold no device names or passage text; exports leave `setup` out.
  `input` and `inputs` are absent where the system doesn't list microphones
  (iPhone and iPad). Unknown versions are ignored, not rejected.
- `part-000000.wav`, etc.: lossless interleaved delivered PCM16 (raw samples
  inside the sealed file; older plain segments had a 44-byte RIFF header). Roll
  at a channel-aligned **256 MiB payload**. Intentional pauses create new parts
  and reset markers.
- `acoustics.bin`: fixed-width **2128-byte little-endian rows**, ordered by recorded
  centre timestamp. Binary search provides bounded time-range lookup.
- `waveform.bin`: little-endian float32 mono absolute peak every 200 ms;
  fractional sample boundaries prevent rate-dependent clock drift.

No other files are written. The engine can also measure experimental voice
quality (H1–H2, spectral slope, CPP), but the app doesn't use or store it: there
is no `phonation.bin`.

Acoustic row layout:

| Offset | Value |
|---|---|
| 0 / 8 / 16 | int64 centre / unique-cell start / end, microseconds |
| 24 | uint32 native quality flags |
| 28 / 32 / 36 | float32 RMS dBFS / F0 Hz / periodicity |
| 40 / 44 / 48 | float32 estimated F1 / F2 / F3 Hz |
| 52 | float32 observed chunk peak (diagnostic) |
| 56 / 60 / 64 / 68 / 72 | int32 input rate / analysis rate / frame / hop / FFT sizes |
| 76–2127 | 513 float32 spectral dBFS magnitudes |

NaN is a storage sentinel for unavailable F0/formants, never a displayed metric.
STFT magnitudes are real native measurements. Schema 1 fixes default 10 kHz
analysis/1024 FFT/5 kHz ceiling and records 50 ms/20 ms window/hop metadata.
Future layout/configuration changes require a schema migration, not silently
loading old bytes with new assumptions. Stored summaries are not recalculated
when current preferences change.

Writer owns copies of queued PCM, capped at 2 MiB including in-flight chunks;
only an incomplete channel frame is retained across callback fragments. No
silent drop on overflow. Async RandomAccessFile operations handle disk IO;
DSP, waveform summarizing, binary decoding and large recording analysis run
on worker isolates. Metadata grows per segment, not per audio sample. Fixed
histogram/statistics memory does not grow with recording duration.

Metadata uses a flushed sibling staging file then rename. Completed analysis
sidecars are renamed from `.pending` files before publishing a completed
summary. Save moves the folder within the same root; failed Save leaves a draft
for retry. These are logical transaction boundaries, not a guarantee of directory
fsync/power-loss durability on every filesystem.

Recovery is explicit. For sealed segments it keeps every complete, authentic
chunk, drops a torn tail and appends a fresh end marker (a file it cannot
authenticate is never truncated). For older plain segments it validates the
canonical WAV header, infers full PCM frames from file lengths, truncates a torn
channel frame and repairs RIFF lengths. Known pause/roll markers are preserved; unknown last parts reset
conservatively and are labelled interrupted. Unwritten OS cache data cannot be
recovered. Damaged/missing metadata remains visible and deletable rather than
inventing measurements. Recovery never automatically saves a session.

Ordinary Live Analysis remains transient. This new workflow writes temporary
recordings only after explicit Start/consent and keeps them until Save/discard,
or until an interrupted draft is explicitly recovered/deleted. Files are local
and encrypted; a device backup can only hold the encrypted files, because the
key is not backed up. No uploads, cloud processing, auth or telemetry.

## In a browser

The browser version writes the same files in the same sealed format, through
[`packages/voice_io`](../packages/voice_io), which gives the app a file system
inside the browser:

- **Where**: the IndexedDB database `voice_lab_files` of the site, under
  `/data/support` for application support. Files are held in memory and written
  through in 64 KiB blocks, so a growing recording rewrites only its last block.
- **Temporary files** (`/tmp`, including audio decrypted for playback) stay in
  memory and never reach the browser's storage.
- **Recording key**: browsers have no secure key store, so the key is kept in
  the site's own storage. Someone who can use the browser profile could reach
  it, so this protects less than on other platforms.
- **One tab**: a Web Lock lets only one tab open the files. Any other tab shows
  a notice instead of the app.
- **Encryption and Argon2id** run from the same Monocypher compiled to
  WebAssembly, so backups move between browsers and the other platforms.
- **Losing it**: clearing the site's data or closing a private window deletes
  everything, and Safari can clear it after a while without a visit. The app
  says this once before the first save.

## Backups

Settings → Recordings & privacy → Back up & restore writes one `.vlbackup` file
and reads it back. Nothing is made or uploaded automatically.

```text
header  40 B   "VLBACKUP" | u32 version (1) | u32 Argon2id memory KiB |
               u32 passes | u32 reserved (0) | 16 B salt
body           a sealed file (voice_vault format, 64 KiB chunks) whose master
               key is Argon2id(passphrase, salt), 64 MiB, 3 passes, 1 lane
archive        "VLARCHV1" | entries | u16 0
entry          u16 name length | UTF-8 name | u64 size | size bytes
```

- **Contents**: `manifest.json`; every readable saved session's files
  (`sessions/<id>/session.json`, `part-NNNNNN.wav`, `acoustics.bin`,
  `waveform.bin`), decrypted from this device's key; reference recordings
  (`references/ref_<32 hex>/sample.wav`, `sample.json`, `consent.json`,
  `corpus.draft.json`); and `practice_log.json`. Drafts and settings are not
  included. Sessions that cannot be decrypted are left out and counted.
- **Encryption**: everything after the header is XChaCha20-Poly1305 in
  authenticated chunks, so a wrong passphrase, a truncated file or any changed
  byte fails to open. The header holds no secrets. Argon2id output is checked
  byte for byte against OpenSSL 3.5. The passphrase (8 characters or more) is
  never stored.
- **Restore**: entries are read in order. Only the names above are accepted
  (anything else, including path tricks, is ignored and never written). Each
  session or reference recording is written to a staging folder, re-encrypted
  with this device's key, and moved into place only when complete: a session
  needs a decryptable `session.json` and every audio part it lists, a reference
  recording its `sample.wav` and `sample.json`. Anything already on the device
  is left untouched and counted. A damaged backup keeps what was restored before
  the damage. The practice log is merged by entry, existing entries winning.
- **Delivery**: on Android and iOS the file goes to the share sheet (Save to
  Files, Drive and so on), which streams it from disk; on desktop it is copied to
  the place chosen in the save dialog; in a browser it is saved as a download. The temporary copy is deleted afterwards.

