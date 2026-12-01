import CMiniz
import Foundation

final class ZIPTracks: AudioArchiveReader {
    private var zip = mz_zip_archive()
    let largestBlock: UInt64 = 0
    let scratchBytes: UInt64 = 0

    var count: Int { Int(mz_zip_reader_get_num_files(&zip)) }

    init(_ url: URL) throws {
        // Bound native ZIP bookkeeping independently of the larger Wii archive budget.
        zip.m_pAlloc = { _, items, size in
            guard let bytes = zipAllocationSize(items: items, size: size) else { return nil }
            return malloc(bytes)
        }
        zip.m_pRealloc = { _, address, items, size in
            guard let bytes = zipAllocationSize(items: items, size: size) else { return nil }
            return realloc(address, bytes)
        }
        zip.m_pFree = { _, address in free(address) }
        let flags = UInt32(MZ_ZIP_FLAG_DO_NOT_SORT_CENTRAL_DIRECTORY.rawValue)
        let opened = url.withUnsafeFileSystemRepresentation { mz_zip_reader_init_file(&zip, $0, flags) }
        guard opened != 0 else { throw ImportError.invalidArchive }
    }

    deinit { mz_zip_reader_end(&zip) }

    func member(at index: Int) throws -> ArchiveMember {
        let entryIndex = UInt32(index)
        var stat = mz_zip_archive_file_stat()
        let validation = UInt32(MZ_ZIP_FLAG_VALIDATE_HEADERS_ONLY.rawValue)
        guard mz_zip_reader_file_stat(&zip, entryIndex, &stat) != 0, stat.m_is_supported != 0,
              mz_zip_validate_file(&zip, entryIndex, validation) != 0 else {
            throw ImportError.invalidArchive
        }
        let mode = (stat.m_external_attr >> 16) & 0xf000
        let safe = (mode == 0 || mode == 0x4000 || mode == 0x8000) && stat.m_external_attr & 0x0400 == 0
        return ArchiveMember(name: try name(at: entryIndex), bytes: stat.m_uncomp_size,
                             directory: stat.m_is_directory != 0, safeType: safe)
    }

    func content(at index: Int, bytes: Int, full: Bool) throws -> Data {
        guard full else { return try verifiedPrefix(at: UInt32(index)) }
        var data = Data(count: max(1, bytes))
        let verified = data.withUnsafeMutableBytes { buffer in
            mz_zip_reader_extract_to_mem(&zip, UInt32(index), buffer.baseAddress, buffer.count, 0)
        }
        guard verified != 0 else { throw ImportError.invalidArchive }
        data.count = bytes
        return data
    }

    private func verifiedPrefix(at index: UInt32) throws -> Data {
        var prefix = Data()
        let verified = withUnsafeMutablePointer(to: &prefix) { output in
            mz_zip_reader_extract_to_callback(&zip, index, { context, offset, bytes, count in
                if offset == 0, let context, let bytes {
                    context.assumingMemoryBound(to: Data.self).pointee = Data(bytes: bytes, count: min(7, count))
                }
                return count
            }, output, 0)
        }
        guard verified != 0 else { throw ImportError.invalidArchive }
        return prefix
    }

    private func name(at index: UInt32) throws -> String {
        let length = mz_zip_reader_get_filename(&zip, index, nil, 0)
        guard (2...512).contains(length) else { throw ImportError.unsafeArchive }
        var buffer = [CChar](repeating: 0, count: Int(length))
        guard mz_zip_reader_get_filename(&zip, index, &buffer, length) == length,
              !buffer.dropLast().contains(0),
              let name = String(validating: buffer.dropLast().map { UInt8(bitPattern: $0) }, as: UTF8.self) else {
            throw ImportError.unsafeArchive
        }
        return name
    }
}

private func zipAllocationSize(items: Int, size: Int) -> Int? {
    let (bytes, overflow) = items.multipliedReportingOverflow(by: size)
    guard !overflow, (0...(2 << 20)).contains(bytes) else { return nil }
    return bytes
}
