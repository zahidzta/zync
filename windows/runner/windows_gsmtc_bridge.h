#ifndef RUNNER_WINDOWS_GSMTC_BRIDGE_H_
#define RUNNER_WINDOWS_GSMTC_BRIDGE_H_

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Matches Dart PlaybackStatus enum order.
typedef enum ZyncPlaybackStatus {
  kZyncPlaybackStopped = 0,
  kZyncPlaybackPlaying = 1,
  kZyncPlaybackPaused = 2,
  kZyncPlaybackBuffering = 3,
  kZyncPlaybackUnknown = 4,
} ZyncPlaybackStatus;

typedef struct ZyncGsmtcSnapshot {
  char title[256];
  char artist[256];
  int32_t status;
  int64_t position_ms;
  int64_t duration_ms;
  int64_t updated_at_epoch_ms;
  bool can_play;
  bool can_pause;
  bool can_next;
  bool can_previous;
  bool can_seek;
  // -1 when unavailable, 0..100 when known.
  int32_t volume_percent;
} ZyncGsmtcSnapshot;

typedef void (*ZyncGsmtcStateCallback)(const ZyncGsmtcSnapshot* snapshot,
                                       const uint8_t* artwork_data,
                                       uint32_t artwork_size,
                                       void* user_data);

void* ZyncGsmtcCreate(ZyncGsmtcStateCallback callback, void* user_data);
void ZyncGsmtcDestroy(void* handle);
bool ZyncGsmtcGetSnapshot(void* handle,
                          ZyncGsmtcSnapshot* out_snapshot,
                          uint8_t* out_artwork,
                          uint32_t artwork_capacity,
                          uint32_t* out_artwork_size);
bool ZyncGsmtcPlay(void* handle);
bool ZyncGsmtcPause(void* handle);
bool ZyncGsmtcNext(void* handle);
bool ZyncGsmtcPrevious(void* handle);
bool ZyncGsmtcSeek(void* handle, int64_t position_ms);
bool ZyncGsmtcVolumeUp(void* handle);
bool ZyncGsmtcVolumeDown(void* handle);

#ifdef __cplusplus
}  // extern "C"
#endif

#endif  // RUNNER_WINDOWS_GSMTC_BRIDGE_H_
