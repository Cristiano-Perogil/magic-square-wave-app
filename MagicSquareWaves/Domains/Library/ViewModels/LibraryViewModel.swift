import Foundation
import Observation
import PlayerDomain
import PlayerStorage

@MainActor @Observable
final class LibraryViewModel {
    struct Removal {
        let albumID: String
        let trackID: String?
    }

    private let library: LibraryStore
    private let resolveTitles: @Sendable (AlbumMetadata, TrackTitleInput) async throws -> [String: String]
    let artwork: LibraryArtworkModel
    let notices: AppNotices
    private var didLoad = false
    @ObservationIgnored private var lastLibraryRevision = -1
    private(set) var games: [LibraryGame] = []
    private(set) var isLoading = true
    private(set) var isImporting = false
    var importFeedback: LibraryImportFeedback?
    private(set) var normalizingAlbums: Set<String> = []
    @ObservationIgnored var didRefresh: (() async -> Void)?
    @ObservationIgnored var didRemove: (() async -> Void)?

    init(
        library: LibraryStore, artwork: LibraryArtworkModel, notices: AppNotices,
        resolveTitles: @escaping @Sendable (AlbumMetadata, TrackTitleInput) async throws -> [String: String]
    ) {
        self.library = library
        self.artwork = artwork
        self.notices = notices
        self.resolveTitles = resolveTitles
    }

    func load(
        prepare: () async throws -> Void, synchronize: () async -> Void
    ) async -> [Track]? {
        guard !didLoad else { return nil }
        didLoad = true
        defer { isLoading = false }
        do {
            try await prepare()
        } catch {
            showError("Coleção inicial indisponível", error)
        }
        await synchronize()
        return await refresh()
    }

    @discardableResult
    func refresh() async -> [Track]? {
        do {
            return try await refreshSnapshot()
        } catch {
            showError("Biblioteca indisponível", error)
            return nil
        }
    }

    func importFiles(_ result: Result<[URL], Error>) async {
        guard !isImporting else { return }
        isImporting = true
        defer { isImporting = false }
        do {
            let urls = try result.get()
            guard !urls.isEmpty else { return }
            var added = 0
            var duplicates = 0
            var issues: [String] = []
            for url in urls {
                guard LibraryImportTypes.accepts(url) else {
                    issues.append("\(url.lastPathComponent). Formato incompatível.")
                    continue
                }
                do {
                    let report = try await library.importFile(url)
                    added += report.added
                    duplicates += report.duplicates
                    issues.append(contentsOf: report.issues)
                } catch {
                    issues.append("\(url.lastPathComponent). \(error.localizedDescription)")
                }
            }
            do {
                try await refreshSnapshot()
            } catch {
                issues.append("Não foi possível atualizar a biblioteca. \(error.localizedDescription)")
            }
            importFeedback = LibraryImportFeedback(added: added, duplicates: duplicates, issues: issues)
        } catch {
            importFeedback = LibraryImportFeedback(error: error)
        }
    }

    func remove(_ removal: Removal) async {
        do {
            try await library.remove(albumID: removal.albumID, trackID: removal.trackID)
        } catch {
            showError("Falha ao remover", error)
        }
        await refresh()
        await didRemove?()
    }

    func normalizeTitles(for game: LibraryGame) async {
        guard games.contains(where: { $0.id == game.id }), normalizingAlbums.insert(game.id).inserted else { return }
        defer { normalizingAlbums.remove(game.id) }
        do {
            switch try await library.normalizeInstalledTitles(albumID: game.id, resolve: resolveTitles) {
            case .updated:
                await refresh()
                return
            case .unchanged:
                notices.alert = AppNotices.Notice(title: "Nenhum título novo",
                                                 message: "As correspondências confirmadas já estavam salvas.")
                return
            case .unavailable:
                break
            }
        } catch is CancellationError {
            return
        } catch {
            // The same notice covers an unavailable reference and an empty result.
        }
        if games.contains(where: { $0.id == game.id }) {
            notices.showTitleNormalizationFailure(for: game.name)
        }
    }

    func relationships(for albumID: String) async throws -> [String: String] {
        try await library.trackRelationships(for: albumID)
    }

    func albumID(forCatalogKey key: String) -> String? {
        let id = LibraryStore.albumID(forCatalogKey: key)
        return games.contains(where: { $0.id == id }) ? id : nil
    }

    var consoleShortcuts: [ConsolePresentation] {
        Set(games.compactMap(\.console)).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func albums(for console: ConsolePresentation) -> [LibraryGame] {
        games.filter { $0.console == console }
    }

    func acceptRelationship(albumID: String, key: String, trackID: String) async throws {
        try await library.saveTrackRelationship(albumID: albumID, key: key, trackID: trackID)
    }

    @discardableResult
    private func refreshSnapshot() async throws -> [Track] {
        let snapshot = try await library.snapshot()
        let tracks = snapshot.tracks
        guard snapshot.revision >= lastLibraryRevision else { return tracks }
        lastLibraryRevision = snapshot.revision
        let albums = snapshot.artworkAlbums
        artwork.update(albums: albums)
        let tracksByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        games = albums.map { album in
            let members = album.trackIDs.compactMap { tracksByID[$0] }.sorted {
                let order = $0.sourceName.localizedStandardCompare($1.sourceName)
                if order != .orderedSame { return order == .orderedAscending }
                if $0.trackIndex != $1.trackIndex { return $0.trackIndex < $1.trackIndex }
                return $0.id < $1.id
            }
            let titled = members.map { track in
                album.metadata?.trackTitles?[track.id].map(track.withTitle) ?? track
            }
            return LibraryGame(id: album.id, name: album.title, platform: album.platform, tracks: titled,
                               metadata: album.metadata, trackAliases: album.trackAliases)
        }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        await didRefresh?()
        return tracks
    }

    private func showError(_ title: String, _ error: Error) {
        notices.show(title, error.localizedDescription)
    }
}
