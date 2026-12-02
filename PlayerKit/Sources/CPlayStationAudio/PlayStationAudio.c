#include "PlayStationAudio.h"
#include "psx/psx.h"

#include <pthread.h>
#include <stdlib.h>
#include <string.h>

enum {
    biosSize = 512 * 1024,
    ramSize = 2 * 1024 * 1024,
    headerSize = 0x800,
    sampleClocks = 768
};

struct MSWPlayStationAudio {
    psx_t *machine;
    unsigned clocks;
    bool started;
    bool prepared;
};

static void silence_logs(void) {
    log_set_quiet(true);
}

void msw_ps1_destroy(MSWPlayStationAudio *audio) {
    if (!audio)
        return;
    psx_destroy(audio->machine);
    free(audio);
}

MSWPlayStationAudio *msw_ps1_create(const uint8_t *bios, size_t size) {
    if (!bios || size != biosSize)
        return NULL;

    static pthread_once_t logOnce = PTHREAD_ONCE_INIT;
    pthread_once(&logOnce, silence_logs);
    MSWPlayStationAudio *audio = calloc(1, sizeof(*audio));
    uint8_t *biosCopy = malloc(size);
    psx_t *machine = psx_create();
    if (!audio || !biosCopy || !machine) {
        free(machine);
        free(biosCopy);
        free(audio);
        return NULL;
    }
    if (psx_init(machine, NULL, NULL)) {
        psx_destroy(machine);
        free(biosCopy);
        free(audio);
        return NULL;
    }

    memcpy(biosCopy, bios, size);
    machine->bios->buf = biosCopy;
    psx_cpu_set_a_kcall_hook(machine->cpu, NULL);
    psx_cpu_set_b_kcall_hook(machine->cpu, NULL);
    audio->machine = machine;
    // OpenBIOS hands off to its shell here, after the RAM kernel has been initialized.
    for (unsigned i = 0; i < 2000000; ++i) {
        if (machine->cpu->pc == 0x80030000)
            return audio;
        psx_update(machine);
    }
    msw_ps1_destroy(audio);
    return NULL;
}

static uint32_t read_le32(const uint8_t *bytes) {
    return (uint32_t)bytes[0] | (uint32_t)bytes[1] << 8
        | (uint32_t)bytes[2] << 16 | (uint32_t)bytes[3] << 24;
}

static bool is_ram_address(uint32_t address) {
    const uint32_t segment = address >> 29;
    return (segment == 0 || segment == 4 || segment == 5) && (address & 0x1fffffff) < ramSize;
}

bool msw_ps1_upload(MSWPlayStationAudio *audio, const uint8_t *exe, size_t size) {
    if (!exe || size < headerSize || memcmp(exe, "PS-X EXE", 8) != 0)
        return false;
    const uint32_t address = read_le32(exe + 0x18);
    const uint32_t offset = address & 0x1fffffff;
    const size_t programSize = size - headerSize;
    if (!is_ram_address(address) || programSize > ramSize - offset)
        return false;

    psx_cpu_t *cpu = audio->machine->cpu;
    if (!audio->started) {
        const uint32_t pc = read_le32(exe + 0x10);
        // PSF rips supply the initial SP in the PS-X EXE stack-base field.
        const uint32_t stack = read_le32(exe + 0x30);
        if (!is_ram_address(pc) || pc % 4 != 0 || (stack && !is_ram_address(stack)))
            return false;
        cpu->pc = pc;
        cpu->next_pc = pc + 4;
        cpu->r[28] = read_le32(exe + 0x14);
        cpu->r[29] = stack ? stack : 0x801fff00;
        cpu->r[30] = cpu->r[29];
        cpu->load_d = 0;
        cpu->branch = cpu->branch_taken = cpu->delay_slot = 0;
        audio->started = true;
    }
    memcpy(audio->machine->ram->buf + offset, exe + headerSize, programSize);
    return true;
}

void msw_ps1_set_pal_timing(MSWPlayStationAudio *audio, bool enabled) {
    psx_gpu_t *gpu = audio->machine->gpu;
    if (gpu->pal_timing == enabled)
        return;
    gpu->pal_timing = enabled;
    gpu->line = 0;
    gpu->cycles = 0;
}

static bool uses_psf_compatibility(const uint8_t *ram) {
    bool immediateReturn = false;
    bool uncheckedCallback = false;
    for (size_t offset = 0x10000; offset <= ramSize - 24; offset += 4) {
        const uint8_t *code = ram + offset;
        const uint32_t first = read_le32(code);
        const uint32_t second = read_le32(code + 4);
        const uint32_t third = read_le32(code + 8);
        // lw $ra, offset($sp); jr $ra; addiu $sp, $sp, frameSize
        if ((first >> 16) == 0x8fbf && second == 0x03e00008 &&
            (third >> 16) == 0x27bd && (int16_t)third > 0) {
            immediateReturn = true;
        }
        // A callback wrapper loads its target from a global, saves $ra and calls without a null check.
        if ((first & 0xffe00000) == 0x3c000000 && (second >> 26) == 0x23 &&
            (third >> 16) == 0x27bd && (int16_t)third < 0 &&
            (read_le32(code + 12) >> 16) == 0xafbf) {
            const uint32_t target = (first >> 16) & 31;
            const uint32_t call = read_le32(code + 16);
            if (target != 0 && ((second >> 21) & 31) == target && ((second >> 16) & 31) == target &&
                call == ((target << 21) | 0x0000f809) && read_le32(code + 20) == 0) {
                uncheckedCallback = true;
            }
        }
        if (immediateReturn && uncheckedCallback) {
            return true;
        }
    }
    return false;
}

void msw_ps1_render(MSWPlayStationAudio *audio, int16_t *samples, size_t frames) {
    psx_t *machine = audio->machine;
    if (!audio->prepared) {
        machine->cpu->immediate_loads = uses_psf_compatibility(machine->ram->buf);
        audio->prepared = true;
    }
    for (size_t frame = 0; frame < frames; ++frame) {
        while (audio->clocks < sampleClocks) {
            psx_update(machine);
            const unsigned clocks = machine->cpu->last_cycles;
            audio->clocks += clocks ? clocks : 1;
        }
        audio->clocks -= sampleClocks;
        const uint32_t pair = psx_spu_get_sample(machine->spu);
        samples[frame * 2] = (int16_t)pair;
        samples[frame * 2 + 1] = (int16_t)(pair >> 16);
    }
}
