/*
 * voice_decode: compressed audio files to 16-bit PCM with the system's own
 * decoders (AudioToolbox on Apple platforms, NDK MediaCodec on Android).
 * Other platforms have no decoder: vdec_open returns VDEC_ERR_UNSUPPORTED.
 *
 * Not thread-safe per decoder; separate decoders may run on separate threads.
 */
#ifndef VOICE_DECODE_H
#define VOICE_DECODE_H

#include <stdint.h>

#if defined(_WIN32)
#define VDEC_EXPORT __declspec(dllexport)
#else
#define VDEC_EXPORT __attribute__((visibility("default")))
#endif

#define VDEC_OK 0
#define VDEC_ERR_NOT_AUDIO (-1)   /* not a file the decoder can read */
#define VDEC_ERR_DAMAGED (-2)     /* recognised, but broken */
#define VDEC_ERR_UNREADABLE (-3)  /* missing or no permission */
#define VDEC_ERR_UNSUPPORTED (-4) /* no decoder here for this audio */
#define VDEC_ERR_MEMORY (-5)

#define VDEC_CODEC_OTHER 0
#define VDEC_CODEC_PCM 1
#define VDEC_CODEC_AAC 2
#define VDEC_CODEC_MP3 3
#define VDEC_CODEC_ALAC 4
#define VDEC_CODEC_FLAC 5

/* Opens the file at a UTF-8 path. On success *out is a decoder to close. */
VDEC_EXPORT int32_t vdec_open(const char *path, void **out);

/* Decoded format: sample rate, channels, estimated length in frames at that
 * rate (0 when unknown) and the file's codec. */
VDEC_EXPORT int32_t vdec_info(void *decoder, int32_t *rate, int32_t *channels,
                              int64_t *frames, int32_t *codec);

/* Decodes up to `frames` interleaved frames into `pcm`. Returns the number
 * decoded, 0 at the end, or a negative error. */
VDEC_EXPORT int32_t vdec_read(void *decoder, int16_t *pcm, int32_t frames);

VDEC_EXPORT void vdec_close(void *decoder);

#endif
