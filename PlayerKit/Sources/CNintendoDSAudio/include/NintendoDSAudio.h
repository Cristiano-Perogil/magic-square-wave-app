#ifndef MSW_NINTENDO_DS_AUDIO_H
#define MSW_NINTENDO_DS_AUDIO_H

#include <stddef.h>
#include <stdint.h>

typedef struct MSWNintendoDSAudio MSWNintendoDSAudio;

MSWNintendoDSAudio *msw_ds_create(const uint8_t *rom, size_t size);
void msw_ds_destroy(MSWNintendoDSAudio *audio);
size_t msw_ds_render(MSWNintendoDSAudio *audio, int16_t *samples, size_t frames);

#endif
