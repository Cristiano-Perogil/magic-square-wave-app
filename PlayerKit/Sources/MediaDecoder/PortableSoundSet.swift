import CMiniz
import Foundation
import PlayerDomain

/// A versioned, content-addressed set kept as one media file for an imported ZIP.
/// Library paths are resolved only against members of the set.
public struct PortableSoundSet {
    private static let signature = Data("MSPSF01\0".utf8)
    public static var headerSize: Int { signature.count + 4 }
    public static let maximumInputSize = 8 * 1_024 * 1_024
    public static let maximumSize = 64 * 1_024 * 1_024
    static let maximumROMSize = 32 * 1_024 * 1_024
    static let maximumExecutableSize = (2 * 1_024 * 1_024) + 0x800

    private let members: [String: Data]
    private let originalPaths: [String]
    let version: UInt8
    public let trackPaths: [String]

    public static func version(forArchivePath path: String) -> UInt8? {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "psflib": return 1
        case "2sflib": return 0x24
        default: return PlayableFormat(rawValue: ext)?.portableSoundVersion
        }
    }

    public init(members files: [String: Data], version: UInt8) throws {
        guard (1...512).contains(files.count) else { throw MediaDecodeError.invalidFile }
        var members: [String: Data] = [:]
        var tracks: [String] = []
        var encodedSize = Self.headerSize
        for (path, data) in files {
            let key = try Self.pathKey(path)
            guard Self.version(forArchivePath: path) == version,
                  data.count <= Self.maximumInputSize, members.updateValue(data, forKey: key) == nil else {
                throw MediaDecodeError.invalidFile
            }
            encodedSize += 8 + path.utf8.count + data.count
            guard encodedSize <= Self.maximumSize else { throw MediaDecodeError.invalidFile }
            if PlayableFormat(rawValue: (path as NSString).pathExtension.lowercased()) != nil {
                tracks.append(path)
            }
        }
        self.members = members
        self.version = version
        originalPaths = files.keys.sorted()
        trackPaths = tracks.sorted { $0.lowercased() < $1.lowercased() }
    }

    /// Use the original archive paths to preserve filenames while sharing the stored asset.
    public func encoded() -> Data {
        var result = Self.signature
        Self.append(UInt32(originalPaths.count), to: &result)
        for path in originalPaths {
            guard let data = members[path.precomposedStringWithCanonicalMapping.lowercased()] else { continue }
            Self.append(UInt32(path.utf8.count), to: &result)
            Self.append(UInt32(data.count), to: &result)
            result.append(contentsOf: path.utf8)
            result.append(data)
        }
        return result
    }

    static func isEncoded(_ data: Data) -> Bool { data.starts(with: signature) }

    init(encoded data: Data, version: UInt8) throws {
        guard Self.isEncoded(data), data.count <= Self.maximumSize, data.count >= Self.headerSize else {
            throw MediaDecodeError.invalidFile
        }
        let count = Int(data.psfUInt32(at: Self.signature.count))
        guard (1...512).contains(count) else { throw MediaDecodeError.invalidFile }
        var offset = Self.headerSize
        var files: [String: Data] = [:]
        for _ in 0..<count {
            guard data.count - offset >= 8 else { throw MediaDecodeError.invalidFile }
            let nameSize = Int(data.psfUInt32(at: offset))
            let fileSize = Int(data.psfUInt32(at: offset + 4))
            offset += 8
            guard (1...511).contains(nameSize), fileSize <= Self.maximumInputSize,
                  nameSize + fileSize <= data.count - offset,
                  let path = String(data: data[(offset)..<(offset + nameSize)], encoding: .utf8),
                  files.updateValue(data.subdata(in: (offset + nameSize)..<(offset + nameSize + fileSize)),
                                    forKey: path) == nil else { throw MediaDecodeError.invalidFile }
            offset += nameSize + fileSize
        }
        guard offset == data.count else { throw MediaDecodeError.invalidFile }
        try self.init(members: files, version: version)
    }

    func components(for index: Int) throws -> (main: PortableSoundFile, ordered: [PortableSoundFile]) {
        guard trackPaths.indices.contains(index) else { throw MediaDecodeError.invalidFile }
        return try components(at: Self.pathKey(trackPaths[index]))
    }

    func metadata(at index: Int) throws -> [String: String] {
        try PortableSoundFile(trackData(at: index), version: version).tags
    }

    public func standaloneTrack(at index: Int) throws -> Data? {
        let data = try trackData(at: index)
        let file = try PortableSoundFile(data, version: version)
        return file.requiresLibrary ? nil : data
    }

    private func trackData(at index: Int) throws -> Data {
        guard trackPaths.indices.contains(index), let data = members[try Self.pathKey(trackPaths[index])] else {
            throw MediaDecodeError.invalidFile
        }
        return data
    }

    private func components(at mainPath: String) throws -> (main: PortableSoundFile, ordered: [PortableSoundFile]) {
        var active: Set<String> = []
        var ordered: [PortableSoundFile] = []
        var visited = 0
        func visit(_ path: String) throws -> PortableSoundFile {
            guard let data = members[path] else { throw MediaDecodeError.missingSoundLibrary }
            guard active.count < 8, visited < 32, active.insert(path).inserted else {
                throw MediaDecodeError.invalidFile
            }
            visited += 1
            defer { active.remove(path) }
            let file = try PortableSoundFile(data, version: version)
            let parent = path.split(separator: "/").dropLast().joined(separator: "/")
            func relative(_ name: String) throws -> String {
                let relative = try Self.pathKey(name)
                return parent.isEmpty ? relative : parent + "/" + relative
            }
            if let library = file.tags["_lib"] { _ = try visit(relative(library)) }
            ordered.append(file)
            for index in 2...32 {
                if let library = file.tags["_lib\(index)"] { _ = try visit(relative(library)) }
            }
            return file
        }
        let main = try visit(mainPath)
        return (main, ordered)
    }

    private static func pathKey(_ path: String) throws -> String {
        guard (1...511).contains(path.utf8.count), !path.contains("\\"), !path.contains(":"),
              path.rangeOfCharacter(from: .controlCharacters) == nil,
              path.split(separator: "/", omittingEmptySubsequences: false)
                .allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw MediaDecodeError.invalidFile
        }
        return path.precomposedStringWithCanonicalMapping.lowercased()
    }

    private static func append(_ value: UInt32, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }
}

struct PortableSoundFile {
    let program: Data
    let reserved: Data
    let tags: [String: String]
    var requiresLibrary: Bool { tags.keys.contains { $0.hasPrefix("_lib") } }

    init(_ data: Data, version: UInt8) throws {
        guard (16...PortableSoundSet.maximumInputSize).contains(data.count),
              data.starts(with: [80, 83, 70, version]) else { throw MediaDecodeError.invalidFile }
        let reservedSize = Int(data.psfUInt32(at: 4))
        let compressedSize = Int(data.psfUInt32(at: 8))
        let programStart = 16 + reservedSize
        let programEnd = programStart + compressedSize
        guard programEnd <= data.count else { throw MediaDecodeError.invalidFile }
        let compressed = data[programStart..<programEnd]
        let crc = compressed.withUnsafeBytes { mz_crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
        guard crc == data.psfUInt32(at: 12) else { throw MediaDecodeError.invalidFile }
        program = compressed
        reserved = data[16..<programStart]
        tags = try Self.readTags(data[programEnd...])
    }

    private static func readTags(_ data: Data) throws -> [String: String] {
        guard !data.isEmpty else { return [:] }
        guard data.starts(with: Data("[TAG]".utf8)), data.count <= 64 * 1_024 else {
            throw MediaDecodeError.invalidFile
        }
        let text = String(data: data.dropFirst(5), encoding: .utf8)
            ?? String(data: data.dropFirst(5), encoding: .isoLatin1) ?? ""
        var tags: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "=", maxSplits: 1)
            guard fields.count == 2 else { continue }
            let name = fields[0].trimmingCharacters(in: .whitespaces).lowercased()
            let value = fields[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { tags[name] = value }
        }
        return tags
    }

    func expandedProgram(maximum: Int) throws -> Data {
        guard !program.isEmpty else { return Data() }
        var capacity = min(maximum, max(128, program.count * 4))
        while true {
            var bytes = Data(count: capacity)
            var size = mz_ulong(capacity)
            let result = program.withUnsafeBytes { source in
                bytes.withUnsafeMutableBytes { destination in
                    mz_uncompress(destination.bindMemory(to: UInt8.self).baseAddress, &size,
                                  source.bindMemory(to: UInt8.self).baseAddress, mz_ulong(source.count))
                }
            }
            if result == MZ_OK {
                bytes.count = Int(size)
                return bytes
            }
            guard result == MZ_BUF_ERROR, capacity < maximum else { throw MediaDecodeError.invalidFile }
            capacity = min(capacity * 2, maximum)
        }
    }
}

extension Data {
    func psfUInt32(at offset: Int) -> UInt32 {
        withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
    }
}
