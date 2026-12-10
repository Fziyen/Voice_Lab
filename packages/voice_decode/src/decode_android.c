/* Android: MediaExtractor finds the first audio track and MediaCodec decodes
 * it (AAC and MP3 decoders are required on every Android device; Apple
 * Lossless and others only where the phone has one). Output is 16-bit PCM
 * unless a decoder reports float, which is converted. The channel count is
 * fixed when the file opens; a mono recording the decoder hands over as
 * stereo (HE-AAC does) is mixed back to mono. */
#include "voice_decode.h"

#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaExtractor.h>
#include <media/NdkMediaFormat.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define TIMEOUT_US 5000
/* Give up on a decoder that stops producing output after all input:
 * 400 × 5 ms. */
#define MAX_IDLE 400
#define PCM_FLOAT 4

typedef struct {
  int fd;
  AMediaExtractor *extractor;
  AMediaCodec *codec;
  int32_t rate, channels, codec_id, pcm_float;
  int32_t track_channels; /* what the file says */
  int32_t out_channels;   /* what the decoder gives */
  int64_t frames;
  int input_done, output_done, format_known, failed;
  int64_t produced;      /* samples decoded in all */
  int16_t *buf;          /* decoded, not yet read; interleaved */
  size_t start, end, cap; /* samples */
} Decoder;

static int32_t codec_of(const char *mime) {
  if (!strcmp(mime, "audio/mp4a-latm") || !strcmp(mime, "audio/aac"))
    return VDEC_CODEC_AAC;
  if (!strcmp(mime, "audio/mpeg")) return VDEC_CODEC_MP3;
  if (!strcmp(mime, "audio/alac")) return VDEC_CODEC_ALAC;
  if (!strcmp(mime, "audio/flac")) return VDEC_CODEC_FLAC;
  if (!strcmp(mime, "audio/raw")) return VDEC_CODEC_PCM;
  return VDEC_CODEC_OTHER;
}

/* The rate and channel count are settled by the first output format; later
 * changes only change how output is converted. */
static void read_output_format(Decoder *d) {
  AMediaFormat *f = AMediaCodec_getOutputFormat(d->codec);
  if (!f) return;
  int32_t v = 0;
  if (!d->format_known && AMediaFormat_getInt32(f, AMEDIAFORMAT_KEY_SAMPLE_RATE, &v) &&
      v > 0)
    d->rate = v;
  if (AMediaFormat_getInt32(f, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &v) && v > 0)
    d->out_channels = v;
  if (AMediaFormat_getInt32(f, "pcm-encoding", &v)) d->pcm_float = v == PCM_FLOAT;
  AMediaFormat_delete(f);
  if (!d->format_known) {
    if (d->out_channels < 1) d->out_channels = d->track_channels;
    d->channels =
        d->track_channels == 1 && d->out_channels == 2 ? 1 : d->out_channels;
  }
  d->format_known = 1;
}

static int reserve(Decoder *d, size_t samples) {
  if (d->start > 0 && d->start == d->end) d->start = d->end = 0;
  if (d->end + samples <= d->cap) return 1;
  if (d->start > 0) {
    memmove(d->buf, d->buf + d->start, (d->end - d->start) * sizeof *d->buf);
    d->end -= d->start;
    d->start = 0;
    if (d->end + samples <= d->cap) return 1;
  }
  size_t cap = d->cap ? d->cap : 16384;
  while (cap < d->end + samples) cap *= 2;
  int16_t *grown = realloc(d->buf, cap * sizeof *grown);
  if (!grown) return 0;
  d->buf = grown;
  d->cap = cap;
  return 1;
}

static float sample_at(const Decoder *d, const uint8_t *data, size_t i) {
  if (d->pcm_float) {
    float s;
    memcpy(&s, data + 4 * i, 4);
    return s == s ? s * 32767.0f : 0.0f;
  }
  int16_t v;
  memcpy(&v, data + 2 * i, 2);
  return v;
}

static int16_t clip16(float v) {
  if (v > 32767.0f) return 32767;
  if (v < -32768.0f) return -32768;
  return (int16_t)lrintf(v);
}

/* Adds decoded output, converted to 16-bit with the fixed channel count:
 * averaged to mono, or channels beyond the decoder's repeat its last. */
static int append(Decoder *d, const uint8_t *data, size_t bytes) {
  size_t in = (size_t)(d->out_channels > 0 ? d->out_channels : d->channels);
  size_t ch = (size_t)d->channels;
  size_t frames = bytes / (d->pcm_float ? 4u : 2u) / in;
  if (!reserve(d, frames * ch)) return 0;
  d->produced += (int64_t)(frames * ch);
  if (!d->pcm_float && in == ch) {
    memcpy(d->buf + d->end, data, frames * ch * 2);
    d->end += frames * ch;
    return 1;
  }
  for (size_t f = 0; f < frames; f++) {
    if (ch == 1) {
      float sum = 0;
      for (size_t c = 0; c < in; c++) sum += sample_at(d, data, f * in + c);
      d->buf[d->end++] = clip16(sum / (float)in);
    } else {
      for (size_t c = 0; c < ch; c++)
        d->buf[d->end++] = clip16(sample_at(d, data, f * in + (c < in ? c : in - 1)));
    }
  }
  return 1;
}

/* One round of feeding input and taking output. Returns 0, or a negative
 * error. Sets output_done at the end of the stream. */
static int32_t pump(Decoder *d, int *idle) {
  if (!d->input_done) {
    ssize_t in = AMediaCodec_dequeueInputBuffer(d->codec, TIMEOUT_US);
    if (in >= 0) {
      size_t cap = 0;
      uint8_t *buf = AMediaCodec_getInputBuffer(d->codec, (size_t)in, &cap);
      if (!buf) return VDEC_ERR_DAMAGED;
      ssize_t n = AMediaExtractor_readSampleData(d->extractor, buf, cap);
      if (n < 0) {
        AMediaCodec_queueInputBuffer(d->codec, (size_t)in, 0, 0, 0,
                                     AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM);
        d->input_done = 1;
      } else {
        int64_t t = AMediaExtractor_getSampleTime(d->extractor);
        if (AMediaCodec_queueInputBuffer(d->codec, (size_t)in, 0, (size_t)n,
                                         t < 0 ? 0 : (uint64_t)t,
                                         0) != AMEDIA_OK)
          return VDEC_ERR_DAMAGED;
        AMediaExtractor_advance(d->extractor);
      }
    }
  }
  AMediaCodecBufferInfo info;
  ssize_t out = AMediaCodec_dequeueOutputBuffer(d->codec, &info, TIMEOUT_US);
  if (out >= 0) {
    *idle = 0;
    if (!d->format_known) read_output_format(d);
    if (info.size > 0) {
      size_t size = 0;
      uint8_t *data = AMediaCodec_getOutputBuffer(d->codec, (size_t)out, &size);
      if (data && info.offset >= 0 && (size_t)info.offset + (size_t)info.size <= size &&
          !append(d, data + info.offset, (size_t)info.size)) {
        AMediaCodec_releaseOutputBuffer(d->codec, (size_t)out, false);
        return VDEC_ERR_MEMORY;
      }
    }
    AMediaCodec_releaseOutputBuffer(d->codec, (size_t)out, false);
    if (info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) d->output_done = 1;
  } else if (out == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
    *idle = 0;
    read_output_format(d);
  } else if (out == AMEDIACODEC_INFO_TRY_AGAIN_LATER) {
    if (d->input_done && ++*idle > MAX_IDLE) d->output_done = 1;
  } else if (out != AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED) {
    return VDEC_ERR_DAMAGED;
  }
  return VDEC_OK;
}

void vdec_close(void *decoder) {
  Decoder *d = decoder;
  if (!d) return;
  if (d->codec) {
    AMediaCodec_stop(d->codec);
    AMediaCodec_delete(d->codec);
  }
  if (d->extractor) AMediaExtractor_delete(d->extractor);
  if (d->fd >= 0) close(d->fd);
  free(d->buf);
  free(d);
}

int32_t vdec_open(const char *path, void **out) {
  if (!out) return VDEC_ERR_UNREADABLE;
  *out = NULL;
  if (!path) return VDEC_ERR_UNREADABLE;
  int fd = open(path, O_RDONLY | O_CLOEXEC);
  if (fd < 0) return VDEC_ERR_UNREADABLE;
  struct stat st;
  if (fstat(fd, &st) != 0) {
    close(fd);
    return VDEC_ERR_UNREADABLE;
  }
  if (st.st_size <= 0) {
    close(fd);
    return VDEC_ERR_NOT_AUDIO;
  }
  Decoder *d = calloc(1, sizeof *d);
  if (!d) {
    close(fd);
    return VDEC_ERR_MEMORY;
  }
  d->fd = fd;
  d->extractor = AMediaExtractor_new();
  if (!d->extractor ||
      AMediaExtractor_setDataSourceFd(d->extractor, fd, 0, st.st_size) !=
          AMEDIA_OK) {
    vdec_close(d);
    return VDEC_ERR_NOT_AUDIO;
  }
  size_t tracks = AMediaExtractor_getTrackCount(d->extractor);
  AMediaFormat *format = NULL;
  const char *mime = NULL;
  for (size_t i = 0; i < tracks && !format; i++) {
    AMediaFormat *f = AMediaExtractor_getTrackFormat(d->extractor, i);
    const char *m = NULL;
    if (f && AMediaFormat_getString(f, AMEDIAFORMAT_KEY_MIME, &m) && m &&
        !strncmp(m, "audio/", 6)) {
      AMediaExtractor_selectTrack(d->extractor, i);
      format = f;
      mime = m;
    } else if (f) {
      AMediaFormat_delete(f);
    }
  }
  if (!format) {
    vdec_close(d);
    return VDEC_ERR_NOT_AUDIO;
  }
  int32_t v = 0;
  int64_t duration = 0;
  if (AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_SAMPLE_RATE, &v)) d->rate = v;
  if (AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &v))
    d->track_channels = d->channels = v;
  AMediaFormat_getInt64(format, AMEDIAFORMAT_KEY_DURATION, &duration);
  d->codec_id = codec_of(mime);
  d->codec = AMediaCodec_createDecoderByType(mime);
  if (!d->codec) {
    /* Audio, but this phone has no decoder for it. */
    AMediaFormat_delete(format);
    vdec_close(d);
    return VDEC_ERR_UNSUPPORTED;
  }
  if (AMediaCodec_configure(d->codec, format, NULL, NULL, 0) != AMEDIA_OK ||
      AMediaCodec_start(d->codec) != AMEDIA_OK) {
    AMediaFormat_delete(format);
    vdec_close(d);
    return VDEC_ERR_DAMAGED;
  }
  AMediaFormat_delete(format); /* mime pointed into it; not used after this */
  /* HE-AAC and others settle their real rate and channels with the first
   * output, so decode until it's known. */
  int idle = 0;
  while (!d->format_known && !d->output_done) {
    int32_t r = pump(d, &idle);
    if (r < 0) {
      vdec_close(d);
      return r == VDEC_ERR_MEMORY ? r : VDEC_ERR_DAMAGED;
    }
  }
  /* The stream ended without a single decoded sample. */
  if (d->output_done && d->end == 0) {
    vdec_close(d);
    return VDEC_ERR_DAMAGED;
  }
  if (d->rate < 1 || d->channels < 1 || d->channels > 8) {
    vdec_close(d);
    return VDEC_ERR_NOT_AUDIO;
  }
  if (duration > 0) d->frames = (int64_t)((double)duration * d->rate / 1e6 + 0.5);
  *out = d;
  return VDEC_OK;
}

int32_t vdec_info(void *decoder, int32_t *rate, int32_t *channels,
                  int64_t *frames, int32_t *codec) {
  Decoder *d = decoder;
  if (!d) return VDEC_ERR_UNREADABLE;
  if (rate) *rate = d->rate;
  if (channels) *channels = d->channels;
  if (frames) *frames = d->frames;
  if (codec) *codec = d->codec_id;
  return VDEC_OK;
}

int32_t vdec_read(void *decoder, int16_t *pcm, int32_t frames) {
  Decoder *d = decoder;
  if (!d || !pcm || frames <= 0) return VDEC_ERR_UNREADABLE;
  if (d->failed) return VDEC_ERR_DAMAGED;
  size_t want = (size_t)frames * (size_t)d->channels;
  int idle = 0;
  while (d->end - d->start < want && !d->output_done) {
    int32_t r = pump(d, &idle);
    if (r < 0) {
      d->failed = 1;
      /* Hand over what was decoded before the damage. */
      if (d->end - d->start >= (size_t)d->channels) break;
      return r;
    }
  }
  /* The stream ended without a single decoded sample. */
  if (d->produced == 0) {
    d->failed = 1;
    return VDEC_ERR_DAMAGED;
  }
  size_t have = d->end - d->start;
  size_t n = (have < want ? have : want) / (size_t)d->channels;
  memcpy(pcm, d->buf + d->start, n * (size_t)d->channels * sizeof *pcm);
  d->start += n * (size_t)d->channels;
  return (int32_t)n;
}
