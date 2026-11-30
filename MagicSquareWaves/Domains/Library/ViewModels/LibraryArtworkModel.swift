import Foundation
import Observation
import PlayerCatalog
import PlayerStorage

@MainActor @Observable
final class LibraryArtworkModel {
    struct ArtworkChoice: Identifiable {
        let album: LibraryArtworkAlbum
        let games: [ArtworkGame]
        var id: String { album.id }
    }

    private let library: LibraryStore
    @ObservationIgnored var didUpdateArtwork: ((String) async -> Void)?
    @ObservationIgnored var notify: ((String, String) -> Void)?
    private let credentials: ArtworkCredentials
    private let artworkSource: any ArtworkProvider

    var providerName: String { artworkSource.name }
    var integrationURL: URL { artworkSource.integrationURL }
    private var artworkAlbums: [LibraryArtworkAlbum] = []
    private var artworkURLs: [String: URL] = [:]
    private var artworkRequests: Set<String> = []
    @ObservationIgnored private var artworkAttempts: [String: LibraryArtworkAlbum] = [:]
    @ObservationIgnored private var artworkPriority: Set<String> = []
    @ObservationIgnored private var hasArtworkSnapshot = false
    @ObservationIgnored private var artworkLookupTask: Task<Void, Never>?
    private(set) var hasArtworkKey: Bool
    var artworkChoice: ArtworkChoice?

    init(library: LibraryStore, provider: any ArtworkProvider, credentials: ArtworkCredentials) {
        self.library = library
        artworkSource = provider
        self.credentials = credentials
        hasArtworkKey = credentials.key() != nil
    }

    func update(albums: [LibraryArtworkAlbum]) {
        let installed = Set(albums.map(\.id))
        artworkPriority.formIntersection(installed)
        if hasArtworkSnapshot {
            let previous = Dictionary(uniqueKeysWithValues: artworkAlbums.map { ($0.id, $0) })
            for album in albums where artworkURLs[album.id] == nil && previous[album.id] != album {
                artworkPriority.insert(album.id)
            }
        }
        hasArtworkSnapshot = true
        artworkAlbums = albums
        artworkAttempts = artworkAttempts.filter { installed.contains($0.key) }
        artworkURLs = artworkURLs.filter { installed.contains($0.key) }
        for album in albums {
            if let url = album.imageURL { artworkURLs[album.id] = url }
        }
        scheduleArtworkLookups()
    }

    func canFindArtwork(for albumID: String) -> Bool {
        hasArtworkKey && artworkURLs[albumID] == nil &&
            artworkAlbums.contains { $0.id == albumID && $0.title != "Sem jogo identificado" }
    }

    func artworkURL(forAlbumID id: String) -> URL? { artworkURLs[id] }

    private func scheduleArtworkLookups() {
        guard hasArtworkKey, artworkLookupTask == nil else { return }
        artworkLookupTask = Task {
            defer { artworkLookupTask = nil }
            while hasArtworkKey, let album = nextArtworkLookup() {
                artworkPriority.remove(album.id)
                artworkAttempts[album.id] = album
                await fetchArtwork(for: album, interactive: false)
            }
        }
    }

    private func nextArtworkLookup() -> LibraryArtworkAlbum? {
        var firstPending: LibraryArtworkAlbum?
        for album in artworkAlbums where artworkURLs[album.id] == nil
            && !artworkRequests.contains(album.id) && album.title != "Sem jogo identificado"
            && artworkAttempts[album.id] != album {
            if artworkPriority.contains(album.id) { return album }
            if firstPending == nil { firstPending = album }
        }
        return firstPending
    }

    func saveArtworkKey(_ input: String) {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.count <= 128,
              key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            notify?("Chave inválida", "Copie a chave das preferências do \(providerName).")
            return
        }
        do {
            try credentials.save(key)
            hasArtworkKey = true
            artworkAttempts.removeAll()
            scheduleArtworkLookups()
        } catch {
            showError("Não foi possível salvar a chave", error)
        }
    }

    func removeArtworkKey() {
        do {
            try credentials.remove()
            hasArtworkKey = false
            artworkChoice = nil
            artworkAttempts.removeAll()
        } catch {
            showError("Não foi possível remover a chave", error)
        }
    }

    func findArtwork(forAlbumID id: String) async {
        guard let album = artworkAlbums.first(where: { $0.id == id }) else { return }
        await fetchArtwork(for: album, interactive: true)
    }

    func isLookingUpArtwork(forAlbumID id: String) -> Bool { artworkRequests.contains(id) }

    func artworkPreview(for game: ArtworkGame) async -> ArtworkPreview? {
        guard let key = credentials.key(),
              let preview = try? await artworkSource.preview(for: game, key: key),
              credentials.key() == key else { return nil }
        return preview
    }

    private func fetchArtwork(for album: LibraryArtworkAlbum, interactive: Bool) async {
        guard let key = credentials.key(), artworkRequests.insert(album.id).inserted else { return }
        defer { artworkRequests.remove(album.id) }
        do {
            let match = ArtworkMatch(
                title: album.title, alternativeTitle: album.alternativeTitle,
                platform: album.platform, releaseDate: album.releaseDate
            )
            var candidates: [ArtworkGame] = []
            var seen: Set<String> = []
            for title in match.queries {
                guard credentials.key() == key else { return }
                let results = try await artworkSource.findGames(title, key: key)
                candidates.append(contentsOf: results.filter { seen.insert($0.id).inserted })
            }
            guard credentials.key() == key else { return }
            if let game = match.automaticCandidate(in: candidates) {
                try await downloadArtwork(for: game, album: album, key: key, interactive: interactive)
            } else if interactive, !candidates.isEmpty {
                artworkChoice = ArtworkChoice(album: album, games: match.rankedSuggestions(in: candidates))
            } else if interactive {
                notify?("Capa indisponível", "O \(providerName) não encontrou este jogo.")
            }
        } catch {
            if interactive, credentials.key() == key { showError("Não foi possível buscar a capa", error) }
        }
    }

    func chooseArtwork(_ game: ArtworkGame, reference: URL?, for album: LibraryArtworkAlbum) async {
        guard let key = credentials.key(), artworkRequests.insert(album.id).inserted else { return }
        defer { artworkRequests.remove(album.id) }
        do {
            try await downloadArtwork(for: game, reference: reference, album: album, key: key, interactive: true)
        } catch {
            if credentials.key() == key { showError("Não foi possível baixar a capa", error) }
        }
    }

    private func downloadArtwork(
        for game: ArtworkGame, reference: URL? = nil,
        album: LibraryArtworkAlbum, key: String, interactive: Bool
    ) async throws {
        let jpeg = try await artworkSource.artwork(for: game, reference: reference, key: key)
        guard credentials.key() == key else { return }
        guard let jpeg else {
            if interactive {
                notify?("Capa indisponível", "Este jogo não tem capa quadrada no \(providerName).")
            }
            return
        }
        guard let url = try await library.saveArtwork(jpeg, for: album.id),
              artworkAlbums.contains(where: { $0.id == album.id }) else { return }
        artworkURLs[album.id] = url
        await didUpdateArtwork?(album.id)
    }

    private func showError(_ title: String, _ error: Error) {
        notify?(title, error.localizedDescription)
    }
}
