import Foundation
import Observation
import PlayerDomain

@MainActor @Observable
final class PlaylistPickerModel {
    enum Filter: String, CaseIterable {
        case albums = "Álbuns", tracks = "Faixas", games = "Jogos"
    }

    struct Group: Identifiable {
        let name: String
        let albums: [LibraryGame]
        var id: String { name }
    }

    var filter = Filter.albums
    var search = ""
    private(set) var entries: [PlaylistEntry] = []

    func albums(in games: [LibraryGame]) -> [LibraryGame] {
        games.filter { matches($0.name) }
    }

    func groups(in games: [LibraryGame]) -> [Group] {
        let grouped = Dictionary(grouping: games) { album in
            album.metadata?.title ?? album.tracks.first?.game ?? album.name
        }
        return grouped.compactMap { name, albums in
            matches(name) ? Group(name: name, albums: albums) : nil
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func tracks(in album: LibraryGame) -> [Track] {
        matches(album.name) ? album.tracks : album.tracks.filter { matches($0.title) }
    }

    func select(_ track: Track, in album: LibraryGame) {
        entries.append(PlaylistEntry(albumID: album.id, trackID: track.id))
    }

    func select(_ albums: [LibraryGame]) {
        for album in albums {
            for track in album.tracks { select(track, in: album) }
        }
    }

    private func matches(_ title: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || title.localizedStandardContains(query)
    }
}
