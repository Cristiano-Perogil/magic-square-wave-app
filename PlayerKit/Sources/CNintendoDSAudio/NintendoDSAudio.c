#include "NintendoDSAudio.h"

#include <math.h>
#include <pthread.h>
#include <time.h>

#define SE_AUDIO_SAMPLE_RATE 44100
#include "Core/sb_types.h"
#define printf(...) ((void)0)
#include "Core/arm7.h"
#include "Core/nds.h"
#undef printf

struct MSWNintendoDSAudio {
    sb_emu_state_t emulator;
    nds_t machine;
    nds_scratch_t scratch;
};

bool se_load_bios_file(const char *name, const char *base, const char *file, uint8_t *data, size_t size) {
    return false;
}

void msw_ds_destroy(MSWNintendoDSAudio *audio) {
    if (!audio)
        return;
    nds_unload(&audio->machine, &audio->scratch);
    free(audio->emulator.rom_data);
    free(audio);
}

static uint32_t read_le32(const uint8_t *bytes) {
    return (uint32_t)bytes[0] | (uint32_t)bytes[1] << 8
        | (uint32_t)bytes[2] << 16 | (uint32_t)bytes[3] << 24;
}

static bool valid_program(const uint8_t *rom, size_t size, unsigned header, bool arm7) {
    const uint32_t offset = read_le32(rom + header);
    const uint32_t address = read_le32(rom + header + 8);
    const uint32_t length = read_le32(rom + header + 12);
    if (!length || offset > size || length > size - offset || (length | address | offset) % 4 != 0)
        return false;
    const uint64_t end = (uint64_t)address + length;
    const bool mainMemory = address >= 0x02000000 && end <= 0x02400000;
    const bool arm7Memory = arm7 && address >= 0x037f8000 && end <= 0x03810000;
    return mainMemory || arm7Memory;
}

MSWNintendoDSAudio *msw_ds_create(const uint8_t *rom, size_t size) {
    if (!rom || size < 1024 || size > 32 * 1024 * 1024 ||
        !valid_program(rom, size, 0x20, false) || !valid_program(rom, size, 0x30, true))
        return NULL;

    MSWNintendoDSAudio *audio = calloc(1, sizeof(*audio));
    if (!audio)
        return NULL;
    audio->emulator.rom_data = malloc(size);
    if (!audio->emulator.rom_data) {
        free(audio);
        return NULL;
    }
    audio->emulator.rom_size = size;
    memcpy(audio->emulator.rom_data, rom, size);
    strcpy(audio->emulator.rom_path, "audio.nds");

    // ARM decoder tables are shared and initialized on first use by the core.
    static pthread_once_t armTables = PTHREAD_ONCE_INIT;
    pthread_once(&armTables, arm7_prepare_tables);
    if (!nds_load_rom(&audio->emulator, &audio->machine, &audio->scratch)) {
        msw_ds_destroy(audio);
        return NULL;
    }
    return audio;
}

size_t msw_ds_render(MSWNintendoDSAudio *audio, int16_t *samples, size_t frames) {
    sb_ring_buffer_t *ring = &audio->emulator.audio_ring_buff;
    size_t written = 0;
    for (unsigned emptyTicks = 0; written < frames && emptyTicks < 4;) {
        if (sb_ring_buffer_size(ring) < 2) {
            nds_tick(&audio->emulator, &audio->machine, &audio->scratch);
            ++emptyTicks;
            continue;
        }
        const size_t available = sb_ring_buffer_size(ring) / 2;
        const size_t count = frames - written < available ? frames - written : available;
        for (size_t sample = 0; sample < count * 2; ++sample)
            samples[written * 2 + sample] = ring->data[ring->read_ptr++ % SB_AUDIO_RING_BUFFER_SIZE];
        written += count;
        emptyTicks = 0;
    }
    return written;
}
