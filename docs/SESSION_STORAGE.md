# Local practice storage contract — schema 1

Root: application-support `practice_sessions/{drafts|saved}/{session-id}`.
Identifiers and segment basenames are constrained; manifests cannot supply
arbitrary relative/absolute audio paths. There is no recording duration limit.

- `session.json`: date/name/notes, delivered PCM rate/channels, ordered WAV frame
  counts and continuity-reset markers, frozen pitch boundaries/version, engine
  identity/settings, interruption text and completed summary.
- `part-000000.wav`, etc.: lossless interleaved delivered PCM16, canonical 44-byte
  RIFF headers. Roll at a channel-aligned **256 MiB payload** (below 32-bit RIFF
  length limits). Intentional pauses create new parts and reset markers.
- `acoustics.bin`: fixed-width **2128-byte little-endian rows**, ordered by recorded
  centre timestamp. Binary search provides bounded time-range lookup.
- `phonation.bin` (new engine0.0.4 sessions):40-byte schema1 rows paired one-for-one
  with acoustic centres; nullable uncorrected H1–H2/slope/CPP/contrast and
  availability mask. Original acoustic layout unchanged. Missing legacy data stays
  unavailable; new summaries require the sidecar. [Layout/version/validation](VOCAL_WEIGHT_ANALYSIS.md).
- `waveform.bin`: little-endian float32 mono absolute peak every 200 ms;
  fractional sample boundaries prevent rate-dependent clock drift.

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

Recovery is explicit. It validates our canonical WAV header/format, infers full
PCM frames from actual file lengths, truncates a torn channel frame and repairs
RIFF lengths. Known pause/roll markers are preserved; unknown last parts reset
conservatively and are labelled interrupted. Unwritten OS cache data cannot be
recovered. Damaged/missing metadata remains visible and deletable rather than
inventing measurements. Recovery never automatically saves a session.

Ordinary Live Analysis remains transient. This new workflow writes temporary
recordings only after explicit Start/consent and keeps them until Save/discard,
or until an interrupted draft is explicitly recovered/deleted. Files are local,
not app-encrypted; OS backups may include drafts and saved sessions. No exports,
uploads, cloud processing, auth or telemetry were introduced.
