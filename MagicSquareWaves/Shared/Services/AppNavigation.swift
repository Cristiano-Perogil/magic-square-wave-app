import Observation

@MainActor @Observable
final class AppNavigation {
    enum Tab: Hashable {
        case library, playlists, catalog, settings
    }

    var selection: Tab = .library
    var libraryPath: [String] = []

    func openAlbum(_ id: String) {
        libraryPath = [id]
        selection = .library
    }
}
