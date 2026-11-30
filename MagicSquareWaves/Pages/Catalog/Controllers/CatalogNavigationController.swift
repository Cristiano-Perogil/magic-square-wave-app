import Observation
import PlayerCatalog

@MainActor @Observable
final class CatalogNavigationController {
    private(set) var path: [CatalogRoute] = []
    private(set) var album: CatalogAlbumModel?

    func selectConsole(_ console: CatalogConsole) {
        guard path.isEmpty else { return }
        path.append(.console(console))
    }

    func navigate(to routes: [CatalogRoute], catalog: CatalogClient) {
        let game = routes.reversed().compactMap { route -> CatalogGame? in
            if case let .game(game) = route { return game }
            return nil
        }.first
        if album?.game.id != game?.id {
            album?.cancelLoading()
            album = game.map { CatalogAlbumModel(catalog: catalog, game: $0) }
        }
        path = routes
    }
}
