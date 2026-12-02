import Foundation
import Observation
import PlayerDomain
import PlayerStorage

@MainActor @Observable
final class PlaylistLibraryModel {
    private let store: PlaylistStore
    private let didSave: (SavedPlaylist) async -> Void
    private let didRemove: (UUID) async -> Void

    init(store: PlaylistStore, didSave: @escaping (SavedPlaylist) async -> Void, didRemove: @escaping (UUID) async -> Void) {
        self.store = store
        self.didSave = didSave
        self.didRemove = didRemove
    }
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
        await didSave(playlist)
    }

    func remove(_ playlist: SavedPlaylist) async throws {
        try await store.remove(playlist.id)
        await load()
        await didRemove(playlist.id)
    }
}
