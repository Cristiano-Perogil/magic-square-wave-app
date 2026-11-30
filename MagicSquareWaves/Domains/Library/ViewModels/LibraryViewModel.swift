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
    let artwork: LibraryArtworkModel
    let notices: AppNotices
    private var didLoad = false
    @ObservationIgnored private var lastLibraryRevision = -1
    private(set) var games: [LibraryGame] = []
    private(set) var isLoading = true
    private(set) var isImporting = false
    @ObservationIgnored var didRefresh: (() async -> Void)?
    @ObservationIgnored var didRemove: (() async -> Void)?

    init(library: LibraryStore, artwork: LibraryArtworkModel, notices: AppNotices) {
        self.library = library
        self.artwork = artwork
        self.notices = notices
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
                do {
                    let report = try await library.importFile(url)
                    added += report.added
                    duplicates += report.duplicates
                    issues.append(contentsOf: report.issues)
                } catch {
                    issues.append("\(url.lastPathComponent) — \(error.localizedDescription)")
                }
            }
            try await refreshSnapshot()
            let imported = added == 1 ? "1 faixa adicionada" : "\(added) faixas adicionadas"
            let existing = duplicates == 1 ? "1 faixa já na biblioteca" : "\(duplicates) faixas já na biblioteca"
            notices.current = AppNotices.Notice(
                title: added > 0 ? "Importação concluída" : "Nenhuma faixa nova",
                message: "\(imported) · \(existing)",
                issues: issues
            )
        } catch {
            showError("Falha na importação", error)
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

    func relationships(for albumID: String) async throws -> [String: String] {
        try await library.trackRelationships(for: albumID)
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
            return LibraryGame(id: album.id, name: album.title, platform: album.platform, tracks: members, metadata: album.metadata)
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
