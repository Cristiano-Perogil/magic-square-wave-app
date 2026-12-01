#include "SevenZip.h"

#include "SDK/7z.h"
#include "SDK/7zCrc.h"
#include "SDK/7zFile.h"

#include <fcntl.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

enum {
    metadataBudget = 16 * 1024 * 1024,
    decoderBudget = 32 * 1024 * 1024,
    inMemoryBlock = 8 * 1024 * 1024,
    inputBufferBytes = 128 * 1024
};

typedef union {
    max_align_t alignment;
    size_t size;
} AllocationHeader;

typedef struct {
    ISzAlloc interface;
    size_t budget;
    size_t used;
    bool limitHit;
} BoundedAllocator;

static void *bounded_alloc(ISzAllocPtr interface, size_t size) {
    BoundedAllocator *allocator = (BoundedAllocator *)interface;
    if (size == 0)
        return NULL;
    if (size > allocator->budget - allocator->used) {
        allocator->limitHit = true;
        return NULL;
    }
    AllocationHeader *allocation = malloc(sizeof(*allocation) + size);
    if (!allocation)
        return NULL;
    allocation->size = size;
    allocator->used += size;
    return allocation + 1;
}

static void bounded_free(ISzAllocPtr interface, void *address) {
    if (!address)
        return;
    BoundedAllocator *allocator = (BoundedAllocator *)interface;
    AllocationHeader *allocation = (AllocationHeader *)address - 1;
    allocator->used -= allocation->size;
    free(allocation);
}

typedef struct {
    ISzAlloc interface;
    const char *path;
    size_t limit;
    void *mapping;
    size_t mappingSize;
    MSWSevenZipResult error;
} BlockAllocator;

static void *allocate_block(ISzAllocPtr interface, size_t size) {
    BlockAllocator *allocator = (BlockAllocator *)interface;
    if (size > allocator->limit) {
        allocator->error = MSW7zLimit;
        return NULL;
    }
    if (size <= inMemoryBlock)
        return malloc(size);

    // Back large solid groups with scratch storage reserved before mapping.
    const char suffix[] = ".solid-XXXXXX";
    size_t length = strlen(allocator->path);
    char *scratch = malloc(length + sizeof(suffix));
    if (!scratch)
        return NULL;
    memcpy(scratch, allocator->path, length);
    memcpy(scratch + length, suffix, sizeof(suffix));
    int fd = mkstemp(scratch);
    if (fd < 0 || unlink(scratch) != 0) {
        if (fd >= 0)
            close(fd);
        free(scratch);
        allocator->error = MSW7zNoSpace;
        return NULL;
    }
    free(scratch);
    fstore_t reservation = {
        .fst_flags = F_ALLOCATEALL,
        .fst_posmode = F_PEOFPOSMODE,
        .fst_length = (off_t)size
    };
    void *mapping = MAP_FAILED;
    if (fcntl(fd, F_PREALLOCATE, &reservation) == 0 && ftruncate(fd, (off_t)size) == 0)
        mapping = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (mapping == MAP_FAILED) {
        allocator->error = MSW7zNoSpace;
        return NULL;
    }
    allocator->mapping = mapping;
    allocator->mappingSize = size;
    return mapping;
}

static void free_block(ISzAllocPtr interface, void *address) {
    BlockAllocator *allocator = (BlockAllocator *)interface;
    if (!address)
        return;
    if (address == allocator->mapping) {
        munmap(address, allocator->mappingSize);
        allocator->mapping = NULL;
        allocator->mappingSize = 0;
    } else {
        free(address);
    }
}

struct MSWSevenZip {
    CSzArEx database;
    CFileInStream file;
    CLookToRead2 stream;
    BoundedAllocator metadata;
    BoundedAllocator decoder;
    BlockAllocator blockAllocator;
    uint64_t largestBlock;
    uint32_t block;
    uint8_t *decoded;
    size_t decodedSize;
    char *path;
};

void msw_7z_close(MSWSevenZip *archive) {
    if (!archive)
        return;
    free_block(&archive->blockAllocator.interface, archive->decoded);
    SzArEx_Free(&archive->database, &archive->metadata.interface);
    File_Close(&archive->file.file);
    free(archive->stream.buf);
    free(archive->path);
    free(archive);
}

MSWSevenZipResult msw_7z_open(const char *path, uint32_t maxEntries, MSWSevenZip **result) {
    *result = NULL;
    if (!path)
        return MSW7zInvalid;
    static pthread_once_t crc = PTHREAD_ONCE_INIT;
    pthread_once(&crc, CrcGenerateTable);
    MSWSevenZip *archive = calloc(1, sizeof(*archive));
    if (!archive)
        return MSW7zInvalid;

    archive->block = UINT32_MAX;
    archive->metadata = (BoundedAllocator){{bounded_alloc, bounded_free}, metadataBudget, 0, false};
    archive->decoder = (BoundedAllocator){{bounded_alloc, bounded_free}, decoderBudget, 0, false};
    archive->blockAllocator.interface = (ISzAlloc){allocate_block, free_block};
    SzArEx_Init(&archive->database);
    File_Construct(&archive->file.file);
    archive->path = strdup(path);
    archive->blockAllocator.path = archive->path;
    archive->stream.buf = malloc(inputBufferBytes);
    if (!archive->path || !archive->stream.buf || InFile_Open(&archive->file.file, path) != 0) {
        msw_7z_close(archive);
        return MSW7zInvalid;
    }

    FileInStream_CreateVTable(&archive->file);
    LookToRead2_CreateVTable(&archive->stream, False);
    archive->stream.realStream = &archive->file.vt;
    archive->stream.bufSize = inputBufferBytes;
    LookToRead2_INIT(&archive->stream)
    if (SzArEx_Open(&archive->database, &archive->stream.vt, &archive->metadata.interface,
                    &archive->metadata.interface) != SZ_OK) {
        MSWSevenZipResult error = archive->metadata.limitHit ? MSW7zLimit : MSW7zInvalid;
        msw_7z_close(archive);
        return error;
    }
    if (archive->database.NumFiles > maxEntries || archive->database.db.NumFolders > maxEntries) {
        msw_7z_close(archive);
        return MSW7zLimit;
    }
    for (uint32_t i = 0; i < archive->database.db.NumFolders; ++i) {
        const uint64_t size = SzAr_GetFolderUnpackSize(&archive->database.db, i);
        if (size > archive->largestBlock)
            archive->largestBlock = size;
    }
    archive->blockAllocator.limit = archive->largestBlock;
    *result = archive;
    return MSW7zOK;
}

uint32_t msw_7z_count(const MSWSevenZip *archive) {
    return archive->database.NumFiles;
}

uint64_t msw_7z_largest_block(const MSWSevenZip *archive) {
    return archive->largestBlock;
}

uint64_t msw_7z_scratch_bytes(const MSWSevenZip *archive) {
    return archive->largestBlock > inMemoryBlock ? archive->largestBlock : 0;
}

bool msw_7z_entry(const MSWSevenZip *archive, uint32_t index, MSWSevenZipEntry *entry) {
    const CSzArEx *database = &archive->database;
    if (index >= database->NumFiles)
        return false;
    const uint32_t folder = database->FileToFolder[index];
    if (folder != UINT32_MAX && folder >= database->db.NumFolders)
        return false;
    entry->size = SzArEx_GetFileSize(database, index);
    entry->attributes = SzBitWithVals_Check(&database->Attribs, index) ? database->Attribs.Vals[index] : 0;
    entry->directory = SzArEx_IsDir(database, index) != 0;
    entry->hasChecksum = SzBitWithVals_Check(&database->CRCs, index) ||
        (folder != UINT32_MAX && SzBitWithVals_Check(&database->db.FolderCRCs, folder));
    return true;
}

size_t msw_7z_name(const MSWSevenZip *archive, uint32_t index, uint16_t *destination, size_t capacity) {
    if (index >= archive->database.NumFiles)
        return 0;
    const size_t length = SzArEx_GetFileNameUtf16(&archive->database, index, NULL);
    if (length > capacity)
        return 0;
    return SzArEx_GetFileNameUtf16(&archive->database, index, destination);
}

MSWSevenZipResult msw_7z_read(MSWSevenZip *archive, uint32_t index, const uint8_t **bytes, size_t *size) {
    if (index >= archive->database.NumFiles)
        return MSW7zInvalid;
    archive->decoder.limitHit = false;
    archive->blockAllocator.error = MSW7zOK;
    size_t offset = 0;
    size_t extracted = 0;
    if (SzArEx_Extract(&archive->database, &archive->stream.vt, index, &archive->block,
                       &archive->decoded, &archive->decodedSize, &offset, &extracted,
                       &archive->blockAllocator.interface, &archive->decoder.interface) != SZ_OK) {
        if (archive->blockAllocator.error != MSW7zOK)
            return archive->blockAllocator.error;
        return archive->decoder.limitHit ? MSW7zLimit : MSW7zInvalid;
    }
    *bytes = extracted ? archive->decoded + offset : NULL;
    *size = extracted;
    return MSW7zOK;
}
