#include "NintendoDSP.h"

/* Nintendo DSP ADPCM reconstruction adapted from vgmstream r2168
 * (d9875b1fff307e4759dfb85e49e3d5e6fb196f7c), src/coding/ngc_dsp_decoder.c.
 * The caller validates the packet boundary and decodes at most 14 samples.
 */
void msw_decode_dsp_frame(const uint8_t frame[8], const int16_t coefficients[16],
                          int32_t *history1, int32_t *history2, int first, int count,
                          int16_t *output, int stride) {
    const int scale = 1 << (frame[0] & 15);
    const int predictor = frame[0] >> 4;
    const int index = 2 * (predictor < 8 ? predictor : 7);
    int32_t previous = *history1;
    int32_t older = *history2;

    for (int i = first; i < first + count; ++i) {
        const uint8_t packed = frame[1 + i / 2];
        const int nibble = (i & 1) ? (packed & 15) : (packed >> 4);
        const int delta = nibble < 8 ? nibble : nibble - 16;
        int64_t sample = 1024 + (int64_t)delta * scale * 2048
            + (int64_t)coefficients[index] * previous + (int64_t)coefficients[index + 1] * older;
        /* Floor division preserves the signed rounding of the original arithmetic shift. */
        sample = sample >= 0 ? sample / 2048 : (sample - 2047) / 2048;
        if (sample > INT16_MAX) sample = INT16_MAX;
        if (sample < INT16_MIN) sample = INT16_MIN;
        output[(i - first) * stride] = (int16_t)sample;
        older = previous;
        previous = (int32_t)sample;
    }

    *history1 = previous;
    *history2 = older;
}
