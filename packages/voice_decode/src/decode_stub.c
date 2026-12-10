/* Platforms without a decoder yet (Windows, Linux): every file is refused,
 * so the app keeps to WAV there. */
#include "voice_decode.h"

#include <stddef.h>

int32_t vdec_open(const char *path, void **out) {
  (void)path;
  if (out) *out = NULL;
  return VDEC_ERR_UNSUPPORTED;
}

int32_t vdec_info(void *decoder, int32_t *rate, int32_t *channels,
                  int64_t *frames, int32_t *codec) {
  (void)decoder;
  (void)rate;
  (void)channels;
  (void)frames;
  (void)codec;
  return VDEC_ERR_UNSUPPORTED;
}

int32_t vdec_read(void *decoder, int16_t *pcm, int32_t frames) {
  (void)decoder;
  (void)pcm;
  (void)frames;
  return VDEC_ERR_UNSUPPORTED;
}

void vdec_close(void *decoder) { (void)decoder; }
