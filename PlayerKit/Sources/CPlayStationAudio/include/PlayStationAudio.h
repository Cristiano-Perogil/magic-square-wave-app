#ifndef MSW_PLAYSTATION_AUDIO_H
#define MSW_PLAYSTATION_AUDIO_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct MSWPlayStationAudio MSWPlayStationAudio;

MSWPlayStationAudio *msw_ps1_create(const uint8_t *bios, size_t size);
void msw_ps1_destroy(MSWPlayStationAudio *audio);
bool msw_ps1_upload(MSWPlayStationAudio *audio, const uint8_t *exe, size_t size);
void msw_ps1_set_pal_timing(MSWPlayStationAudio *audio, bool enabled);
void msw_ps1_render(MSWPlayStationAudio *audio, int16_t *samples, size_t frames);

#endif
