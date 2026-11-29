#ifndef MSW_NINTENDO_DSP_H
#define MSW_NINTENDO_DSP_H

#include <stdint.h>

void msw_decode_dsp_frame(const uint8_t frame[8], const int16_t coefficients[16],
                          int32_t *history1, int32_t *history2, int first, int count,
                          int16_t *output, int stride);

#endif
