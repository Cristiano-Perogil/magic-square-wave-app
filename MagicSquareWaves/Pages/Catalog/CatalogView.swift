import PlayerCatalog
import SwiftUI

struct CatalogView: View {
    let catalog: CatalogClient
    @State private var navigation = CatalogNavigationController()

    var body: some View {
        NavigationStack(path: Binding(get: { navigation.path }, set: { navigation.navigate(to: $0, catalog: catalog) })) {
            CatalogBrowseView(catalog: catalog, console: nil, selectConsole: navigation.selectConsole)
                .navigationDestination(for: CatalogRoute.self) { route in
                    switch route {
                    case let .console(console):
                        CatalogBrowseView(catalog: catalog, console: console)
                    case let .game(game):
                        if let album = navigation.album, album.game.id == game.id {
                            CatalogAlbumView(sourceName: catalog.sourceName, model: album)
                        }
                    case .importIssues:
                        if let album = navigation.album {
                            CatalogImportIssuesView(issues: album.downloadState.issues)
                        }
                    }
                }
        }
    }
}
