import Foundation
import MediaDecoder
import PlayerDomain

enum AudioArchiveFormat: String {
    case zip
    case sevenZip = "7z"
}

struct ArchiveMember {
    let name: String
    let bytes: UInt64
    let directory: Bool
    let safeType: Bool
}

protocol AudioArchiveReader: AnyObject {
    var count: Int { get }
    var largestBlock: UInt64 { get }
    var scratchBytes: UInt64 { get }

    func member(at index: Int) throws -> ArchiveMember
    func content(at index: Int, bytes: Int, full: Bool) throws -> Data
}

struct ArchiveTracks {
    private static let archiveExtensions: Set<String> = ["zip", "7z", "rar", "rsn", "tar", "gz", "tgz", "bz2", "xz"]
    private static let unsupportedAudio: Set<String> = [
        "vgm", "vgz", "usf", "miniusf", "usflib", "gbs", "psf2", "minipsf2", "ncsf", "minincsf",
        "mp3", "aac", "m4a", "wav", "flac", "ogg", "opus", "dsp", "adx", "brsar", "bcstm", "bfstm"
    ]
    private static let archiveSignatures: [[UInt8]] = [
        [0x50, 0x4b, 3, 4], [0x50, 0x4b, 5, 6], [0x50, 0x4b, 7, 8],
        [0x1f, 0x8b], [0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c], [0x52, 0x61, 0x72, 0x21, 0x1a, 7]
    ]

    private struct Entry {
        let index: Int
        let member: ArchiveMember
        let path: String
        let ext: String
        let format: PlayableFormat?
        let soundVersion: UInt8?
        let canStage: Bool

        var name: String { (path as NSString).lastPathComponent }
    }

    private let reader: any AudioArchiveReader
    private let entries: [Entry]

    init(_ url: URL, format: AudioArchiveFormat, policies: ImportPolicies, profile: ArchiveProfile?) throws {
        let maxCount = max(policies.standard.entries, policies.wii.entries)
        let reader: any AudioArchiveReader
        switch format {
        case .zip: reader = try ZIPTracks(url)
        case .sevenZip: reader = try SevenZipTracks(url, maxCount: maxCount)
        }
        guard reader.count <= maxCount else { throw ImportError.limitExceeded }
        let entries = try (0..<reader.count).map { index in
            try Self.entry(at: index, from: reader)
        }
        let containsWii = entries.contains { !$0.member.directory && ($0.format?.platformKey == "wii" || $0.format?.platformKey == "playstation") }
        let limits = policies[profile ?? (containsWii ? .largeArchive : .standard)]
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= limits.archiveBytes, entries.count <= limits.entries,
              reader.largestBlock <= UInt64(limits.expandedBytes) else { throw ImportError.limitExceeded }

        let stagedBytes = try Self.validate(entries, limits: limits)
        // Prepared audio and its final copies share the volume with any solid-block scratch file.
        try ArchiveDiskSpace.require(stagedBytes * 2 + Int64(reader.scratchBytes), at: url.deletingLastPathComponent())
        self.reader = reader
        self.entries = entries
    }

    private static func entry(at index: Int, from reader: any AudioArchiveReader) throws -> Entry {
        let member = try reader.member(at: index)
        let path = try validatedPath(member.name, directory: member.directory)
        let ext = (path as NSString).pathExtension.lowercased()
        let format = PlayableFormat(rawValue: ext)
        let soundVersion = PortableSoundSet.version(forArchivePath: path)
        let capacity = soundVersion != nil ? PortableSoundSet.maximumInputSize
            : format.map(MediaDecoder.maximumFileSize)
        let canStage = capacity.map { member.bytes <= UInt64($0) } ?? false
        return Entry(index: index, member: member, path: path, ext: ext, format: format,
                     soundVersion: soundVersion, canStage: canStage)
    }

    private static func validate(_ entries: [Entry], limits: ImportLimits) throws -> Int64 {
        var expanded: UInt64 = 0
        var staged: Int64 = 0
        var soundBytes: [UInt8: Int] = [:]
        var paths: Set<String> = []
        for entry in entries {
            let member = entry.member
            let pathKey = entry.path.precomposedStringWithCanonicalMapping.lowercased()
            guard member.safeType, paths.insert(pathKey).inserted else {
                throw ImportError.unsafeArchive
            }
            guard member.bytes <= UInt64(limits.entryBytes) else { throw ImportError.limitExceeded }
            expanded += member.bytes
            guard expanded <= UInt64(limits.expandedBytes) else { throw ImportError.limitExceeded }
            if member.directory {
                guard member.bytes == 0 else { throw ImportError.invalidArchive }
                continue
            }
            guard !archiveExtensions.contains(entry.ext) else { throw ImportError.unsafeArchive }
            if entry.canStage, let version = entry.soundVersion {
                soundBytes[version, default: PortableSoundSet.headerSize] += 8 + entry.path.utf8.count
                    + Int(member.bytes)
                guard soundBytes[version, default: 0] <= PortableSoundSet.maximumSize else {
                    throw ImportError.limitExceeded
                }
            }
            if entry.canStage { staged += Int64(member.bytes) }
        }
        return staged
    }

    func read(
        playlist: ((Data) -> Void)? = nil,
        portableSound: (String, Data, UInt8) -> Void, consume: (String, Data) throws -> Void
    ) throws -> [String] {
        var issues: [String] = []
        var playlistBytes = 0
        for entry in entries where !entry.member.directory {
            let bytes = Int(entry.member.bytes)
            let readPlaylist = playlist != nil && (entry.ext == "m3u" || entry.ext == "m3u8")
                && bytes <= 64 * 1_024 && playlistBytes + bytes <= 256 * 1_024
            let data = try reader.content(at: entry.index, bytes: bytes, full: entry.canStage || readPlaylist)
            try Self.validateSignature(data, ext: entry.ext)
            if readPlaylist {
                playlistBytes += data.count
                playlist?(data)
            } else if entry.canStage, let version = entry.soundVersion {
                portableSound(entry.path, data, version)
            } else if entry.canStage {
                try consume(entry.name, data)
            } else if entry.format != nil || entry.soundVersion != nil {
                issues.append("\(entry.name) — faixa acima do limite de tamanho do formato.")
            } else if Self.unsupportedAudio.contains(entry.ext) {
                issues.append("\(entry.name) — formato ainda indisponível.")
            }
        }
        return issues
    }

    private static func validatedPath(_ raw: String, directory: Bool) throws -> String {
        let path = directory && raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        guard (1...511).contains(raw.utf8.count), !path.contains("\\"), !path.contains(":"),
              path.rangeOfCharacter(from: .controlCharacters) == nil,
              path.split(separator: "/", omittingEmptySubsequences: false)
                .allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw ImportError.unsafeArchive
        }
        return path
    }

    private static func validateSignature(_ data: Data, ext: String) throws {
        let isArchive = archiveSignatures.contains { data.starts(with: $0) }
        // VGZ is reported as unsupported audio when explicitly identified by its extension.
        guard !isArchive || ext == "vgz" && data.starts(with: [0x1f, 0x8b]) else {
            throw ImportError.unsafeArchive
        }
    }
}
