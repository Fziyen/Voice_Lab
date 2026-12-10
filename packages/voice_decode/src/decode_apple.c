/* iOS and macOS: ExtAudioFile reads M4A (AAC, HE-AAC, ALAC), MP3, AAC
 * (ADTS), CAF, AIFF, FLAC and WAV, and converts to the client format. */
#include "voice_decode.h"

#include <AudioToolbox/AudioToolbox.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
  ExtAudioFileRef file;
  int32_t rate, channels, codec;
  int64_t frames;
} Decoder;

static int32_t codec_of(UInt32 id) {
  switch (id) {
  case kAudioFormatMPEG4AAC:
  case kAudioFormatMPEG4AAC_HE:
  case kAudioFormatMPEG4AAC_HE_V2:
  case kAudioFormatMPEG4AAC_LD:
  case kAudioFormatMPEG4AAC_ELD:
  case kAudioFormatMPEG4AAC_ELD_SBR:
  case kAudioFormatMPEG4AAC_ELD_V2:
    return VDEC_CODEC_AAC;
  case kAudioFormatMPEGLayer3:
    return VDEC_CODEC_MP3;
  case kAudioFormatAppleLossless:
    return VDEC_CODEC_ALAC;
  case kAudioFormatFLAC:
    return VDEC_CODEC_FLAC;
  case kAudioFormatLinearPCM:
    return VDEC_CODEC_PCM;
  default:
    return VDEC_CODEC_OTHER;
  }
}

static int32_t open_error(OSStatus status) {
  switch (status) {
  case kAudioFileInvalidFileError:
  case kAudioFileInvalidChunkError:
  case kAudioFileEndOfFileError:
  case kAudioFileInvalidPacketOffsetError:
  case kAudioFileBadPropertySizeError:
    return VDEC_ERR_DAMAGED;
  case kAudioFilePermissionsError:
    return VDEC_ERR_UNREADABLE;
  case kAudioFileUnsupportedDataFormatError:
    return VDEC_ERR_UNSUPPORTED; /* a known container, an unknown codec */
  default:
    return VDEC_ERR_NOT_AUDIO;
  }
}

/* The best layer the system can play: for HE-AAC that's the full-rate
 * stream with spectral band replication (and stereo for HE-AAC v2), where
 * the file's data format describes only the base layer. */
static AudioStreamBasicDescription playable(ExtAudioFileRef file,
                                            AudioStreamBasicDescription base) {
  AudioFileID id = NULL;
  UInt32 size = sizeof id;
  if (ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioFile, &size,
                              &id) != noErr ||
      !id)
    return base;
  UInt32 bytes = 0;
  if (AudioFileGetPropertyInfo(id, kAudioFilePropertyFormatList, &bytes,
                               NULL) != noErr ||
      bytes < sizeof(AudioFormatListItem))
    return base;
  AudioFormatListItem *list = malloc(bytes);
  if (!list) return base;
  AudioStreamBasicDescription best = base;
  if (AudioFileGetProperty(id, kAudioFilePropertyFormatList, &bytes, list) ==
      noErr) {
    UInt32 index = 0, indexSize = sizeof index;
    if (AudioFormatGetProperty(kAudioFormatProperty_FirstPlayableFormatFromList,
                               bytes, list, &indexSize, &index) == noErr &&
        index < bytes / sizeof(AudioFormatListItem))
      best = list[index].mASBD;
  }
  free(list);
  if (best.mSampleRate <= 0 || best.mChannelsPerFrame == 0) return base;
  return best;
}

int32_t vdec_open(const char *path, void **out) {
  if (!out) return VDEC_ERR_UNREADABLE;
  *out = NULL;
  if (!path) return VDEC_ERR_UNREADABLE;
  FILE *probe = fopen(path, "rb");
  if (!probe) return VDEC_ERR_UNREADABLE;
  int empty = fgetc(probe) == EOF;
  fclose(probe);
  if (empty) return VDEC_ERR_NOT_AUDIO;

  CFURLRef url = CFURLCreateFromFileSystemRepresentation(
      NULL, (const UInt8 *)path, (CFIndex)strlen(path), false);
  if (!url) return VDEC_ERR_UNREADABLE;
  ExtAudioFileRef file = NULL;
  OSStatus status = ExtAudioFileOpenURL(url, &file);
  CFRelease(url);
  if (status != noErr || !file) return open_error(status);

  AudioStreamBasicDescription source = {0};
  UInt32 size = sizeof source;
  status = ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileDataFormat,
                                   &size, &source);
  if (status != noErr || source.mSampleRate < 1 ||
      source.mChannelsPerFrame == 0 || source.mChannelsPerFrame > 8) {
    ExtAudioFileDispose(file);
    return status != noErr ? open_error(status) : VDEC_ERR_NOT_AUDIO;
  }
  AudioStreamBasicDescription best = playable(file, source);
  if (best.mChannelsPerFrame > 8) best = source;

  AudioStreamBasicDescription client = {0};
  client.mSampleRate = best.mSampleRate;
  client.mFormatID = kAudioFormatLinearPCM;
  client.mFormatFlags =
      kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked;
  client.mChannelsPerFrame = best.mChannelsPerFrame;
  client.mBitsPerChannel = 16;
  client.mFramesPerPacket = 1;
  client.mBytesPerFrame = 2 * client.mChannelsPerFrame;
  client.mBytesPerPacket = client.mBytesPerFrame;
  status = ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat,
                                   sizeof client, &client);
  if (status != noErr) {
    ExtAudioFileDispose(file);
    return VDEC_ERR_NOT_AUDIO;
  }

  SInt64 length = 0;
  size = sizeof length;
  if (ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileLengthFrames,
                              &size, &length) != noErr ||
      length < 0)
    length = 0;

  Decoder *d = calloc(1, sizeof *d);
  if (!d) {
    ExtAudioFileDispose(file);
    return VDEC_ERR_MEMORY;
  }
  d->file = file;
  d->rate = (int32_t)(client.mSampleRate + 0.5);
  d->channels = (int32_t)client.mChannelsPerFrame;
  d->codec = codec_of(source.mFormatID);
  /* The length is counted in the file's own frames. */
  d->frames = (int64_t)((double)length * client.mSampleRate /
                            source.mSampleRate +
                        0.5);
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
  if (codec) *codec = d->codec;
  return VDEC_OK;
}

int32_t vdec_read(void *decoder, int16_t *pcm, int32_t frames) {
  Decoder *d = decoder;
  if (!d || !pcm || frames <= 0) return VDEC_ERR_UNREADABLE;
  AudioBufferList list;
  list.mNumberBuffers = 1;
  list.mBuffers[0].mNumberChannels = (UInt32)d->channels;
  list.mBuffers[0].mDataByteSize = (UInt32)frames * 2u * (UInt32)d->channels;
  list.mBuffers[0].mData = pcm;
  UInt32 count = (UInt32)frames;
  OSStatus status = ExtAudioFileRead(d->file, &count, &list);
  if (status != noErr) return VDEC_ERR_DAMAGED;
  return (int32_t)count;
}

void vdec_close(void *decoder) {
  Decoder *d = decoder;
  if (!d) return;
  if (d->file) ExtAudioFileDispose(d->file);
  free(d);
}
