import Observation
import PlayerDomain

@MainActor @Observable
final class AppNavigation {
    enum Tab: Hashable {
        case library, playlists, catalog, settings
    }

    enum LibraryRoute: Hashable {
        case console(ConsolePresentation)
        case album(String)
    }

    var selection: Tab = .library
    var libraryPath: [LibraryRoute] = []

    func openAlbum(_ id: String) {
        libraryPath = [.album(id)]
        selection = .library
    }

    func openConsole(_ console: ConsolePresentation) {
        libraryPath.append(.console(console))
    }

    func reconcileLibraryAlbums(_ existingIDs: Set<String>) {
        if let removed = libraryPath.firstIndex(where: { route in
            guard case let .album(id) = route else { return false }
            return !existingIDs.contains(id)
        }) {
            libraryPath.removeSubrange(removed...)
        }
    }
}
