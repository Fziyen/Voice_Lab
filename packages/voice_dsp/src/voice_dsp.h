#ifndef VOICE_DSP_H
#define VOICE_DSP_H
#include <stdint.h>
#ifdef _WIN32
#define VD_EXPORT __declspec(dllexport)
#else
#define VD_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif
#ifdef __cplusplus
extern "C" {
#endif
/* ABI v1. Mono float32 [-1,1]. Instance belongs to one calling thread.
 * create allocates one opaque state; destroy releases it (NULL is safe).
 * process copies input; never retains caller pointers, never allocates.
 * caller owns result. Spectrum is copied into result, not a borrowed pointer.
 * sample-rate is the PCM stream rate, not necessarily the hardware rate.
 * Input count 1..8192; negative errors do not consume input. Result is newest
 * complete frame (intermediate frames may be overwritten), 0=warming, 1=ready.
 * end_time_us is the input chunk's end on a session-relative sample clock.
 * Reset on gaps. Timestamp is window centre, compensated for FIR lookahead.
 */
#define VD_BINS 513
#define VD_SILENCE 1
#define VD_UNVOICED 2
#define VD_CLIPPED 4
#define VD_FORMANTS_UNAVAILABLE 8
#define VD_WARMING 16
/* Voiced, but too close to the background noise for formants. */
#define VD_NOISY 32
#define VD_MAX_LPC_ORDER 18
#define VD_ENVELOPE_BINS 801
#define VD_LPC_SIGNAL_GATE 1
#define VD_LPC_LOW_ENERGY 2
#define VD_LPC_UNSTABLE 3
#define VD_LPC_RESIDUAL 4
#define VD_LPC_NO_TRIPLE 5
#define VD_LPC_READY 6
typedef struct vd_state vd_state;
typedef struct vd_result {
  int64_t timestamp_us;
  int32_t sample_rate;
  int32_t analysis_rate;
  int32_t frame_size;
  int32_t hop_size;
  int32_t fft_size;
  int32_t flags;
  float rms_db;
  float f0_hz; /* 0 means unavailable */
  float periodicity; /* YIN statistic, NOT a calibrated confidence */
  float f1_hz;
  float f2_hz;
  float f3_hz;
  float spectrum_db[VD_BINS]; /* one-sided amplitude dBFS, floor -100 */
} vd_result;
/* Additive ABI v1 diagnostics. No change to vd_result layout.
 * Copy of latest COMPLETE frame; reset clears it. Single-owner thread.
 * Coefficients define A(z)=1+sum(a[k]*z^-k): the weighted LP fit the formants
 * come from, poles reflected inside the unit circle. residual_ratio is from
 * the autocorrelation fit that gates the frame. Envelope is -20log10|A|,
 * NOT calibrated audio dBFS. Counts are zero when unavailable; never treat
 * zero-filled unused array capacity as measured data. Peak widths are grid
 * envelope -3dB widths, NOT fitted pole bandwidths. All local maxima retained.
 * timestamp is actual LPC window centre; short windows are centred within the
 * 50ms pitch/STFT frame, so odd sample parity can differ by half a sample.
 */
typedef struct vd_diagnostics {
  int64_t timestamp_us;
  int32_t analysis_rate, lpc_order, window_samples, status;
  int32_t coefficient_count, envelope_count, peak_count;
  double residual_ratio;
  double coefficients[VD_MAX_LPC_ORDER+1];
  float envelope_db[VD_ENVELOPE_BINS]; /* 10Hz grid, count limits extent */
  float peak_hz[VD_MAX_LPC_ORDER];
  float peak_width_hz[VD_MAX_LPC_ORDER];
  int32_t peak_eligible[VD_MAX_LPC_ORDER];
} vd_diagnostics;
/* Additive phonation ABI; vd_result layout unchanged. Mask bits identify data.
 * Output spectrum features, not glottal-source/vocal-weight scores.
 * CPP is an unsmoothed research variant, not equivalent to Praat CPPS.
 * copy/reset/owner lifetimes match diagnostics; timestamp matches vd_result. */
#define VD_PHONATION_H1_H2 1
#define VD_PHONATION_TILT 2
#define VD_PHONATION_CPP 4
#define VD_PHONATION_SIGNAL_GATE 1
#define VD_PHONATION_WEAK_HARMONICS 2
#define VD_PHONATION_READY 3
typedef struct vd_phonation {
  int64_t timestamp_us;
  int32_t valid_mask, status, harmonic_count;
  float h1_h2_db, tilt_db_octave, cpp_db, harmonic_contrast_db;
} vd_phonation;
VD_EXPORT int32_t vd_copy_phonation(vd_state *state, vd_phonation *result);
VD_EXPORT vd_state *vd_create(int32_t sample_rate, float formant_ceiling);
/* order=0 automatic (2+analysis_rate/1000), otherwise even 6..18.
 * LPC window 20..50ms; pitch/STFT remain 50ms. Defaults preserve old behavior.
 * No gender presets. Settings are research controls, not validated optima. */
VD_EXPORT vd_state *vd_create_config(int32_t sample_rate, float formant_ceiling,
                                    int32_t lpc_order, float lpc_window_ms);
/* 1=copied, 0=no complete frame since create/reset, -1=invalid pointer.
 * Always copies/clears caller result; never returns a borrowed pointer. */
VD_EXPORT int32_t vd_copy_diagnostics(vd_state *state, vd_diagnostics *result);
VD_EXPORT int32_t vd_process(vd_state *state, const float *mono, int32_t count,
                            int64_t end_time_us, vd_result *result);
VD_EXPORT void vd_reset(vd_state *state);
VD_EXPORT void vd_destroy(vd_state *state);
VD_EXPORT const char *vd_error(int32_t code);
#ifdef __cplusplus
}
#endif
#endif
