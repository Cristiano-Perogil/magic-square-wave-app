import Foundation
import PlayerDomain

struct PlaylistOccurrence: Identifiable {
    let id: UUID
    let item: PlaybackQueueItem?

    static func resolve(_ playlist: SavedPlaylist, games: [LibraryGame]) -> [Self] {
        let albums = Dictionary(uniqueKeysWithValues: games.map { game in
            var tracks = Dictionary(uniqueKeysWithValues: game.tracks.map { ($0.id, $0) })
            for (id, replacement) in game.trackAliases where tracks[id] == nil {
                tracks[id] = tracks[replacement]
            }
            return (game.id, tracks)
        })
        return playlist.entries.map { entry in
            let item = albums[entry.albumID]?[entry.trackID].map {
                PlaybackQueueItem(track: $0, albumID: entry.albumID, entry: entry)
            }
            return Self(id: entry.id, item: item)
        }
    }
}
