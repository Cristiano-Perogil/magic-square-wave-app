import PlayerCatalog
import SwiftUI

struct CatalogView: View {
    let catalog: CatalogClient
    let library: LibraryViewModel
    let navigation: AppNavigation
    @State private var catalogNavigation = CatalogNavigationController()

    var body: some View {
        NavigationStack(path: Binding(get: { catalogNavigation.path }, set: { catalogNavigation.navigate(to: $0, catalog: catalog) })) {
            CatalogBrowseView(catalog: catalog, console: nil, isInLibrary: isInLibrary,
                              selectConsole: catalogNavigation.selectConsole)
                .navigationDestination(for: CatalogRoute.self) { route in
                    switch route {
                    case let .console(console):
                        CatalogBrowseView(catalog: catalog, console: console, isInLibrary: isInLibrary)
                    case let .game(game):
                        if let album = catalogNavigation.album, album.game.id == game.id {
                            CatalogAlbumView(sourceName: catalog.sourceName, model: album,
                                             albumID: library.albumID(forCatalogKey: game.libraryKey),
                                             openAlbum: navigation.openAlbum)
                        }
                    case .importIssues:
                        if let album = catalogNavigation.album {
                            CatalogImportIssuesView(issues: album.downloadState.issues)
                        }
                    }
                }
        }
    }

    private func isInLibrary(_ catalogKey: String) -> Bool {
        library.albumID(forCatalogKey: catalogKey) != nil
    }
}
