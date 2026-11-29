import CMiniz
import Foundation

struct ZIPTracks {
    struct Entry {
        let name: String
        let data: Data
    }

    let tracks: [Entry]
    let issues: [String]

    private static let archiveExtensions: Set<String> = ["zip", "7z", "rar", "rsn", "tar", "gz", "tgz", "bz2", "xz"]
    private static let unsupportedAudio: Set<String> = [
        "vgm", "vgz", "usf", "miniusf", "usflib", "gbs", "psf", "minipsf",
        "mp3", "aac", "m4a", "wav", "flac", "ogg", "opus",
    ]
    private static let archiveSignatures: [[UInt8]] = [
        [0x50, 0x4b, 3, 4], [0x50, 0x4b, 5, 6], [0x50, 0x4b, 7, 8],
        [0x1f, 0x8b], [0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c], [0x52, 0x61, 0x72, 0x21, 0x1a, 7],
    ]

    init(data: Data, limits: ImportLimits) throws {
        guard data.count <= limits.archiveBytes else { throw ImportError.limitExceeded }
        self = try data.withUnsafeBytes { bytes in
            var zip = mz_zip_archive()
            let flags = UInt32(MZ_ZIP_FLAG_DO_NOT_SORT_CENTRAL_DIRECTORY.rawValue)
            guard mz_zip_reader_init_mem(&zip, bytes.baseAddress, bytes.count, flags) != 0 else {
                throw ImportError.invalidArchive
            }
            defer { mz_zip_reader_end(&zip) }
            return try Self.inspect(&zip, limits: limits)
        }
    }

    private init(tracks: [Entry], issues: [String]) {
        self.tracks = tracks
        self.issues = issues
    }

    private static func inspect(_ zip: inout mz_zip_archive, limits: ImportLimits) throws -> Self {
        let count = mz_zip_reader_get_num_files(&zip)
        guard count <= limits.entries else { throw ImportError.limitExceeded }
        var total: UInt64 = 0
        var paths: Set<String> = []
        var tracks: [Entry] = []
        var issues: [String] = []

        for index in 0..<count {
            var stat = mz_zip_archive_file_stat()
            guard mz_zip_reader_file_stat(&zip, index, &stat) != 0,
                  stat.m_is_supported != 0 else {
                throw ImportError.invalidArchive
            }
            let path = try entryPath(&zip, index: index, directory: stat.m_is_directory != 0)
            let mode = (stat.m_external_attr >> 16) & 0xf000
            guard mode == 0 || mode == 0x4000 || mode == 0x8000,
                  stat.m_external_attr & 0x0400 == 0,
                  paths.insert(path.precomposedStringWithCanonicalMapping.lowercased()).inserted else {
                throw ImportError.unsafeArchive
            }
            guard stat.m_uncomp_size <= limits.entryBytes else { throw ImportError.limitExceeded }
            total += stat.m_uncomp_size
            guard total <= limits.expandedBytes else { throw ImportError.limitExceeded }

            let validation = UInt32(MZ_ZIP_FLAG_VALIDATE_HEADERS_ONLY.rawValue)
            guard mz_zip_validate_file(&zip, index, validation) != 0 else {
                throw ImportError.invalidArchive
            }
            if stat.m_is_directory != 0 {
                guard stat.m_uncomp_size == 0 else { throw ImportError.invalidArchive }
                continue
            }
            let ext = (path as NSString).pathExtension.lowercased()
            guard !archiveExtensions.contains(ext) else { throw ImportError.unsafeArchive }

            // Extract every file to validate its CRC. Only SPC payloads are retained.
            var extracted = Data(count: max(1, Int(stat.m_uncomp_size)))
            let verified = extracted.withUnsafeMutableBytes { buffer in
                mz_zip_reader_extract_to_mem(&zip, index, buffer.baseAddress, buffer.count, 0)
            }
            guard verified != 0 else { throw ImportError.invalidArchive }
            extracted.count = Int(stat.m_uncomp_size)
            // VGZ is reported as unsupported audio when explicitly identified by its extension.
            let isArchive = archiveSignatures.contains { extracted.starts(with: $0) }
            guard !isArchive || ext == "vgz" && extracted.starts(with: [0x1f, 0x8b]) else {
                throw ImportError.unsafeArchive
            }
            let name = (path as NSString).lastPathComponent
            if ["spc", "nsf", "nsfe"].contains(ext) {
                tracks.append(Entry(name: name, data: extracted))
            } else if unsupportedAudio.contains(ext) {
                issues.append("\(name) — formato ainda indisponível.")
            }
        }
        return Self(tracks: tracks, issues: issues)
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
