import Foundation
import PlayerDomain

public actor PlaylistStore {
    private let directory: URL

    public init(directory: URL = .applicationSupportDirectory.appending(path: "MagicSquareWaves/Playlists")) {
        self.directory = directory
    }

    public func playlists() throws -> [SavedPlaylist] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let decoder = JSONDecoder()
        return try files.filter { $0.pathExtension == "json" }.map { file in
            try decoder.decode(SavedPlaylist.self, from: Data(contentsOf: file))
        }.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
    }

    public func save(_ playlist: SavedPlaylist) throws {
        guard !playlist.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              Set(playlist.entries.map(\.id)).count == playlist.entries.count else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(playlist).write(to: file(for: playlist.id), options: .atomic)
    }

    public func remove(_ id: UUID) throws {
        let url = file(for: id)
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return
        }
    }

    private func file(for id: UUID) -> URL {
        directory.appending(path: id.uuidString + ".json")
    }
}
