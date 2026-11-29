import Foundation
import Observation
import PlayerDomain
import PlayerStorage

@MainActor @Observable
final class PlaylistLibraryModel {
    private let store = PlaylistStore()
    private(set) var playlists: [SavedPlaylist] = []
    private(set) var isLoading = true
    private(set) var error: String?

    func load() async {
        do {
            playlists = try await store.playlists()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }

    func save(_ playlist: SavedPlaylist) async throws {
        try await store.save(playlist)
        await load()
    }

    func remove(_ playlist: SavedPlaylist) async throws {
        try await store.remove(playlist.id)
        await load()
    }
}
