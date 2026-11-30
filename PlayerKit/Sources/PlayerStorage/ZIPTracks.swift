import CMiniz
import Foundation
import MediaDecoder
import PlayerDomain

struct ZIPTracks {
    private static let archiveExtensions: Set<String> = ["zip", "7z", "rar", "rsn", "tar", "gz", "tgz", "bz2", "xz"]
    private static let unsupportedAudio: Set<String> = [
        "vgm", "vgz", "usf", "miniusf", "usflib", "gbs", "psf", "minipsf",
        "mp3", "aac", "m4a", "wav", "flac", "ogg", "opus", "dsp", "adx", "brsar", "bcstm", "bfstm",
    ]
    private static let archiveSignatures: [[UInt8]] = [
        [0x50, 0x4b, 3, 4], [0x50, 0x4b, 5, 6], [0x50, 0x4b, 7, 8],
        [0x1f, 0x8b], [0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c], [0x52, 0x61, 0x72, 0x21, 0x1a, 7],
    ]

    private struct Entry {
        let index: UInt32
        let stat: mz_zip_archive_file_stat
        let path: String
        let ext: String
        let format: PlayableFormat?
        let canStage: Bool
    }

    static func read(
        _ url: URL, policies: ImportPolicies, profile: ArchiveProfile?,
        playlist: ((Data) -> Void)? = nil, consume: (String, Data) throws -> Void
    ) throws -> [String] {
        var zip = mz_zip_archive()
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
        defer { mz_zip_reader_end(&zip) }

        let count = mz_zip_reader_get_num_files(&zip)
        guard count <= max(policies.standard.entries, policies.wii.entries) else { throw ImportError.limitExceeded }
        let files = try (0..<count).map { index -> Entry in
            var stat = mz_zip_archive_file_stat()
            guard mz_zip_reader_file_stat(&zip, index, &stat) != 0,
                  stat.m_is_supported != 0 else { throw ImportError.invalidArchive }
            let path = try entryPath(&zip, index: index, directory: stat.m_is_directory != 0)
            let ext = (path as NSString).pathExtension.lowercased()
            let format = PlayableFormat(rawValue: ext)
            let canStage = format.map { stat.m_uncomp_size <= MediaDecoder.maximumFileSize(for: $0) } ?? false
            return Entry(index: index, stat: stat, path: path, ext: ext, format: format, canStage: canStage)
        }
        // A manual ZIP can use the Wii budget when it contains a Wii audio entry. Catalog jobs supply their profile.
        let containsWii = files.contains { $0.stat.m_is_directory == 0 && $0.format?.platformKey == "wii" }
        let limits = policies[profile ?? (containsWii ? .wii : .standard)]
        guard count <= limits.entries, mz_zip_get_archive_size(&zip) <= limits.archiveBytes else {
            throw ImportError.limitExceeded
        }

        var total: UInt64 = 0
        var stagedBytes: Int64 = 0
        var paths: Set<String> = []
        for entry in files {
            let stat = entry.stat
            let mode = (stat.m_external_attr >> 16) & 0xf000
            guard mode == 0 || mode == 0x4000 || mode == 0x8000,
                  stat.m_external_attr & 0x0400 == 0,
                  paths.insert(entry.path.precomposedStringWithCanonicalMapping.lowercased()).inserted else {
                throw ImportError.unsafeArchive
            }
            guard stat.m_uncomp_size <= limits.entryBytes else { throw ImportError.limitExceeded }
            total += stat.m_uncomp_size
            guard total <= limits.expandedBytes else { throw ImportError.limitExceeded }

            let validation = UInt32(MZ_ZIP_FLAG_VALIDATE_HEADERS_ONLY.rawValue)
            guard mz_zip_validate_file(&zip, entry.index, validation) != 0 else {
                throw ImportError.invalidArchive
            }
            if stat.m_is_directory != 0 {
                guard stat.m_uncomp_size == 0 else { throw ImportError.invalidArchive }
                continue
            }
            guard !archiveExtensions.contains(entry.ext) else { throw ImportError.unsafeArchive }
            if entry.canStage { stagedBytes += Int64(stat.m_uncomp_size) }
        }
        // Prepared audio and its final copies share the same volume until the database commits.
        try ArchiveDiskSpace.require(stagedBytes * 2, at: url.deletingLastPathComponent())

        return try extract(&zip, entries: files, playlist: playlist, consume: consume)
    }

    private static func extract(
        _ zip: inout mz_zip_archive, entries files: [Entry],
        playlist: ((Data) -> Void)?, consume: (String, Data) throws -> Void
    ) throws -> [String] {
        var issues: [String] = []
        var playlistBytes = 0
        for entry in files where entry.stat.m_is_directory == 0 {
            let stat = entry.stat
            let ext = entry.ext
            let name = (entry.path as NSString).lastPathComponent
            let readPlaylist = playlist != nil && (ext == "m3u" || ext == "m3u8")
                && stat.m_uncomp_size <= 64 * 1_024 && playlistBytes + Int(stat.m_uncomp_size) <= 256 * 1_024
            if entry.canStage || readPlaylist {
                var extracted = Data(count: max(1, Int(stat.m_uncomp_size)))
                let verified = extracted.withUnsafeMutableBytes { buffer in
                    mz_zip_reader_extract_to_mem(&zip, entry.index, buffer.baseAddress, buffer.count, 0)
                }
                guard verified != 0 else { throw ImportError.invalidArchive }
                extracted.count = Int(stat.m_uncomp_size)
                try validateSignature(extracted, ext: ext)
                if readPlaylist {
                    playlistBytes += extracted.count
                    playlist?(extracted)
                } else {
                    try consume(name, extracted)
                }
            } else {
                // Check the full CRC without keeping an unsupported or oversized entry in memory.
                try validateSignature(verifiedPrefix(&zip, index: entry.index), ext: ext)
                if entry.format != nil {
                    issues.append("\(name) — faixa acima do limite de tamanho do formato.")
                } else if unsupportedAudio.contains(ext) {
                    issues.append("\(name) — formato ainda indisponível.")
                }
            }
        }
        return issues
    }

    private static func verifiedPrefix(_ zip: inout mz_zip_archive, index: UInt32) throws -> [UInt8] {
        var prefix: [UInt8] = []
        let verified = withUnsafeMutablePointer(to: &prefix) { output in
            mz_zip_reader_extract_to_callback(&zip, index, { context, offset, bytes, count in
                if offset == 0, let context {
                    context.assumingMemoryBound(to: [UInt8].self).pointee = Array(
                        UnsafeRawBufferPointer(start: bytes, count: min(7, count))
                    )
                }
                return count
            }, output, 0)
        }
        guard verified != 0 else { throw ImportError.invalidArchive }
        return prefix
    }

    private static func validateSignature(_ prefix: some Collection<UInt8>, ext: String) throws {
        let isArchive = archiveSignatures.contains { prefix.starts(with: $0) }
        // VGZ is reported as unsupported audio when explicitly identified by its extension.
        guard !isArchive || ext == "vgz" && prefix.starts(with: [0x1f, 0x8b]) else {
            throw ImportError.unsafeArchive
        }
    }

    private static func entryPath(_ zip: inout mz_zip_archive, index: UInt32, directory: Bool) throws -> String {
        let length = mz_zip_reader_get_filename(&zip, index, nil, 0)
        guard (2...512).contains(length) else { throw ImportError.unsafeArchive }
        var buffer = [CChar](repeating: 0, count: Int(length))
        guard mz_zip_reader_get_filename(&zip, index, &buffer, length) == length,
              !buffer.dropLast().contains(0),
              let raw = String(validating: buffer.dropLast().map { UInt8(bitPattern: $0) }, as: UTF8.self) else {
            throw ImportError.unsafeArchive
        }
        let path = directory && raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        guard !path.contains("\\"), !path.contains(":"),
              path.rangeOfCharacter(from: .controlCharacters) == nil,
              path.split(separator: "/", omittingEmptySubsequences: false)
                .allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw ImportError.unsafeArchive
        }
        return path
    }
}

private func zipAllocationSize(items: Int, size: Int) -> Int? {
    let (bytes, overflow) = items.multipliedReportingOverflow(by: size)
    guard !overflow, (0...(2 << 20)).contains(bytes) else { return nil }
    return bytes
}
