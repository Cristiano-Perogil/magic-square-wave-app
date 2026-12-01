#ifndef MSW_SEVEN_ZIP_H
#define MSW_SEVEN_ZIP_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct MSWSevenZip MSWSevenZip;

typedef enum {
    MSW7zOK = 0,
    MSW7zInvalid,
    MSW7zLimit,
    MSW7zNoSpace
} MSWSevenZipResult;

typedef struct {
    uint64_t size;
    uint32_t attributes;
    bool directory;
    bool hasChecksum;
} MSWSevenZipEntry;

MSWSevenZipResult msw_7z_open(const char *path, uint32_t maxEntries, MSWSevenZip **archive);
void msw_7z_close(MSWSevenZip *archive);
uint32_t msw_7z_count(const MSWSevenZip *archive);
uint64_t msw_7z_largest_block(const MSWSevenZip *archive);
uint64_t msw_7z_scratch_bytes(const MSWSevenZip *archive);
bool msw_7z_entry(const MSWSevenZip *archive, uint32_t index, MSWSevenZipEntry *entry);
size_t msw_7z_name(const MSWSevenZip *archive, uint32_t index, uint16_t *destination, size_t capacity);

// Output remains valid until the next read or close.
MSWSevenZipResult msw_7z_read(MSWSevenZip *archive, uint32_t index, const uint8_t **bytes, size_t *size);

#endif
