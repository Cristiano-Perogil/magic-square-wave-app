import PlayerCatalog
import PlayerDomain

extension CatalogClient {
    func matchingAlbum(for game: LibraryGame) async -> CatalogAlbum? {
        let title = game.metadata?.title ?? game.name
        guard let page = try? await search(query: title, number: 1) else { return nil }
        let name = PlaylistRequest.tokens(title)
        let platform = game.tracks.first?.format.platformKey
        let matches = page.games.filter {
            PlaylistRequest.tokens($0.title) == name && ($0.console.id == platform)
        }
        guard matches.count == 1, let item = matches.first else { return nil }
        return try? await album(for: item)
    }
}
