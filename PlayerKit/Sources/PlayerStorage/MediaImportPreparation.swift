import CryptoKit
import Foundation
import MediaDecoder
import PlayerDomain

enum MediaImportPreparation {
    struct Candidate {
        let track: Track
        let file: URL
        let hasEmbeddedTitle: Bool
    }

    struct PreparedArchive {
        let candidates: [Candidate]
        let issues: [String]
        let playlists: [Data]
    }

    static func archive(
        _ staged: URL, collection: String, policies: ImportPolicies, profile: ArchiveProfile?,
        format: AudioArchiveFormat = .zip, readPlaylists: Bool = false
    ) throws -> PreparedArchive {
        let folder = staged.deletingLastPathComponent()
        var candidates: [Candidate] = []
        var trackIssues: [String] = []
        var playlists: [Data] = []
        var soundFiles: [UInt8: [String: Data]] = [:]
        let acceptPlaylist: ((Data) -> Void)? = readPlaylists ? { playlists.append($0) } : nil
        func stageTrack(name: String, data: Data) throws {
            let file = folder.appending(path: UUID().uuidString)
            let tracks: [Candidate]
            do {
                tracks = try Self.tracks(data, file: file, name: name, collection: collection)
            } catch {
                trackIssues.append("\(Self.displayName(name)) — \(error.localizedDescription)")
                return
            }
            try data.write(to: file)
            candidates += tracks
        }
        let archiveIssues = try ArchiveTracks(staged, format: format, policies: policies, profile: profile).read(
            playlist: acceptPlaylist,
            portableSound: { path, data, version in soundFiles[version, default: [:]][path] = data },
            consume: stageTrack
        )
        for (version, members) in soundFiles {
            let set = try PortableSoundSet(members: members, version: version)
            let file = folder.appending(path: UUID().uuidString)
            let prepared = try prepare(set, file: file, collection: collection, issues: &trackIssues)
            candidates += prepared
        }
        let issues = archiveIssues + trackIssues
        guard !candidates.isEmpty else { throw ImportError.noTracks(issues) }
        return PreparedArchive(candidates: candidates, issues: issues, playlists: playlists)
    }

    static func tracks(_ data: Data, file: URL, name: String, collection: String?) throws -> [Candidate] {
        let filename = name as NSString
        guard let format = PlayableFormat(rawValue: filename.pathExtension.lowercased()) else {
            throw ImportError.unsupportedFile
        }
        let first = try MediaDecoder.open(data, as: format)
        guard format.portableSoundVersion == nil || first.trackCount == 1 else { throw MediaDecodeError.invalidFile }
        let digest = Self.mediaDigest(data)
        return try (0..<first.trackCount).map { index in
            let decoder = index == 0 ? first : try MediaDecoder.open(data, as: format, trackIndex: index)
            return try Self.prepareTrack(
                decoder, file: file, name: name, collection: collection, digest: digest, index: index
            )
        }
    }

    private static func prepare(
        _ set: PortableSoundSet, file: URL, collection: String, issues: inout [String]
    ) throws -> [Candidate] {
        var shared: (data: Data, digest: String)?
        var candidates: [Candidate] = []
        for (index, path) in set.trackPaths.enumerated() {
            let name = (path as NSString).lastPathComponent
            var standaloneFile: (url: URL, data: Data)?
            do {
                if let data = try set.standaloneTrack(at: index) {
                    let ownFile = file.deletingLastPathComponent().appending(path: UUID().uuidString)
                    let tracks = try Self.tracks(data, file: ownFile, name: name, collection: collection)
                    standaloneFile = (ownFile, data)
                    candidates += tracks
                } else {
                    let decoder = try MediaDecoder.open(set, trackIndex: index)
                    if shared == nil {
                        let data = set.encoded()
                        shared = (data, Self.mediaDigest(data))
                    }
                    if let shared {
                        candidates.append(try Self.prepareTrack(
                            decoder, file: file, name: name, collection: collection, digest: shared.digest, index: index
                        ))
                    }
                }
            } catch {
                issues.append("\(Self.displayName(name)) — \(error.localizedDescription)")
            }
            if let standaloneFile { try standaloneFile.data.write(to: standaloneFile.url) }
        }
        if let shared, candidates.contains(where: { $0.file == file }) { try shared.data.write(to: file) }
        return candidates
    }

    private static func mediaDigest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func prepareTrack(
        _ decoder: any StereoDecoder, file: URL, name: String, collection: String?, digest: String, index: Int
    ) throws -> Candidate {
        let filename = name as NSString
        guard let format = PlayableFormat(rawValue: filename.pathExtension.lowercased()) else {
            throw ImportError.unsupportedFile
        }
        var probe = [Int16](repeating: 0, count: 512)
        let frames = try probe.withUnsafeMutableBufferPointer { try decoder.renderFrames(into: $0) }
        guard frames > 0 else { throw MediaDecodeError.decodeFailed }
        let fallback = Self.displayName(filename.deletingPathExtension)
        let ext = "." + filename.pathExtension
        let sourceName = String(fallback.prefix(160 - ext.count)) + ext
        let untitled: String
        switch format {
        case .xa where decoder.trackCount > 1:
            let suffix = " (\(index + 1))"
            untitled = String(fallback.prefix(160 - suffix.count)) + suffix
        case .xa:
            untitled = fallback
        case _ where format.containsSubtracks:
            untitled = "Faixa \(index + 1)"
        default:
            untitled = fallback
        }
        let title = decoder.title ?? untitled
        let track = Track(id: format.usesStorageIndex ? digest + "-\(index)" : digest, title: title,
                          game: decoder.game ?? collection ?? "Sem jogo identificado", collection: collection,
                          sourceName: sourceName)
        return Candidate(track: track, file: file, hasEmbeddedTitle: decoder.title != nil)
    }

    static func displayName(_ name: String) -> String {
        String(name.components(separatedBy: .controlCharacters).joined().prefix(160))
    }
}
