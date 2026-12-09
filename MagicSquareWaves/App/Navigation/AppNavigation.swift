import Foundation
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

    struct TrackDestination: Equatable {
        let id = UUID()
        let albumID: String
        let trackID: String
    }

    var trackDestination: TrackDestination?
    var selection: Tab = .library
    var libraryPath: [LibraryRoute] = []

    func openAlbum(_ id: String) {
        trackDestination = nil
        libraryPath = [.album(id)]
        selection = .library
    }

    func openTrack(albumID: String, trackID: String) {
        openAlbum(albumID)
        trackDestination = TrackDestination(albumID: albumID, trackID: trackID)
    }

    func openConsole(_ console: ConsolePresentation) {
        trackDestination = nil
        libraryPath.append(.console(console))
    }

    func reconcileLibraryAlbums(_ existingIDs: Set<String>) {
        if let destination = trackDestination, !existingIDs.contains(destination.albumID) {
            trackDestination = nil
        }
        if let removed = libraryPath.firstIndex(where: { route in
            guard case let .album(id) = route else { return false }
            return !existingIDs.contains(id)
        }) {
            libraryPath.removeSubrange(removed...)
        }
    }
}
