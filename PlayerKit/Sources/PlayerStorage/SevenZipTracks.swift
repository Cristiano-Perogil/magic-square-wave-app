import CSevenZip
import Foundation

final class SevenZipTracks: AudioArchiveReader {
    private let archive: OpaquePointer

    var count: Int { Int(msw_7z_count(archive)) }
    var largestBlock: UInt64 { msw_7z_largest_block(archive) }
    var scratchBytes: UInt64 { msw_7z_scratch_bytes(archive) }

    init(_ url: URL, maxCount: Int) throws {
        var opened: OpaquePointer?
        try Self.validate(url.withUnsafeFileSystemRepresentation { path in
            msw_7z_open(path, UInt32(maxCount), &opened)
        })
        guard let opened else { throw ImportError.invalidArchive }
        archive = opened
    }

    deinit { msw_7z_close(archive) }

    func member(at index: Int) throws -> ArchiveMember {
        let entryIndex = UInt32(index)
        var entry = MSWSevenZipEntry()
        guard msw_7z_entry(archive, entryIndex, &entry), entry.size == 0 || entry.hasChecksum else {
            throw ImportError.invalidArchive
        }

        var characters = [UInt16](repeating: 0, count: 512)
        let length = characters.withUnsafeMutableBufferPointer {
            msw_7z_name(archive, entryIndex, $0.baseAddress, $0.count)
        }
        guard length > 1, characters[length - 1] == 0,
              let name = String(validating: characters.prefix(length - 1), as: UTF16.self) else {
            throw ImportError.unsafeArchive
        }
        let attributes = entry.attributes
        let mode = attributes >> 16 & 0xf000
        let expectedMode: UInt32 = entry.directory ? 0x4000 : 0x8000
        let safe = (mode == 0 || mode == expectedMode) && attributes & 0x0400 == 0
        return ArchiveMember(name: name, bytes: entry.size, directory: entry.directory, safeType: safe)
    }

    func content(at index: Int, bytes: Int, full: Bool) throws -> Data {
        var address: UnsafePointer<UInt8>?
        var extracted = 0
        try Self.validate(msw_7z_read(archive, UInt32(index), &address, &extracted))
        guard extracted == bytes else { throw ImportError.invalidArchive }
        if bytes == 0 { return Data() }
        guard let address else { throw ImportError.invalidArchive }
        return Data(bytes: address, count: full ? bytes : min(7, bytes))
    }

    private static func validate(_ result: MSWSevenZipResult) throws {
        switch result {
        case MSW7zOK: return
        case MSW7zLimit: throw ImportError.limitExceeded
        case MSW7zNoSpace: throw ArchiveDiskSpace.Failure.insufficient
        default: throw ImportError.invalidArchive
        }
    }
}
