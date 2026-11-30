import Foundation
import PlayerDomain

public struct TrackTitleReference: Sendable {
    public let filename: String
    public let title: String
    public let trackIndex: Int?

    public init(filename: String, title: String, trackIndex: Int? = nil) {
        self.filename = filename
        self.title = title
        self.trackIndex = trackIndex
    }
}

public enum TrackTitleNormalizer {
    private struct TrackKey: Hashable {
        let filename: String
        let index: Int?
    }

    public static func titles(for input: TrackTitleInput, references: [TrackTitleReference] = []) -> [String: String] {
        let byFile = Dictionary(grouping: input.tracks, by: { key($0.sourceName) })
        let sidecars = input.playlists.flatMap(NESPlaylistTitles.references)
        let local = grouped(sidecars)
        let remote = grouped(references)
        var titles: [String: String] = [:]
        for (filename, tracks) in byFile {
            let uniqueFile = Set(tracks.map(\.storageName)).count == 1
            for track in tracks {
                if input.embeddedTitleTrackIDs.contains(track.id), let title = validTitle(track.title) {
                    titles[track.id] = title
                    continue
                }
                // An NSFE playlist can reorder its raw tune numbers. Its labels come from the decoder.
                guard uniqueFile, track.format != .nsfe else { continue }
                let index = track.format.containsSubtracks ? track.trackIndex : nil
                let identity = TrackKey(filename: filename, index: index)
                let candidates = local[identity] ?? remote[identity] ?? []
                if candidates.count == 1, let title = candidates.first {
                    titles[track.id] = title
                }
            }
        }
        return titles
    }

    private static func grouped(_ references: [TrackTitleReference]) -> [TrackKey: Set<String>] {
        var result: [TrackKey: Set<String>] = [:]
        for reference in references {
            guard let title = validTitle(reference.title) else { continue }
            let identity = TrackKey(filename: key(reference.filename), index: reference.trackIndex)
            result[identity, default: []].insert(title)
        }
        return result
    }

    private static func validTitle(_ name: String) -> String? {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 160,
              !["<?>", "-", "?", "unknown", "untitled"].contains(title.lowercased()),
              !title.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        return title
    }

    private static func key(_ filename: String) -> String {
        filename.precomposedStringWithCanonicalMapping.lowercased()
    }
}
