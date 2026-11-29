import MediaPlayer
import Foundation
import Observation
import PlayerAudio
import PlayerCatalog
import PlayerDomain
import PlayerStorage
import SwiftUI
import UIKit

@MainActor
@Observable
final class PlayerViewModel {
    struct Game: Identifiable, Hashable {
        let name: String
        let tracks: [Track]
        let metadata: AlbumMetadata?
        var id: String { name }
    }

    struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        var issues: [String] = []
    }

    struct ArtworkChoice: Identifiable {
        let album: LibraryArtworkAlbum
        let games: [SteamGridDB.Game]
        var id: String { album.id }
    }

    private let library: LibraryStore
    private let audio: AudioPlayback
    private let artworkSource = SteamGridDB()
    private var artworkAlbums: [LibraryArtworkAlbum] = []
    private var artworkAlbumIDsByTrack: [String: String] = [:]
    private var artworkURLs: [String: URL] = [:]
    private var artworkRequests: Set<String> = []
    @ObservationIgnored private var artworkAttempts: [String: LibraryArtworkAlbum] = [:]
    @ObservationIgnored private var artworkPriority: Set<String> = []
    @ObservationIgnored private var hasArtworkSnapshot = false
    @ObservationIgnored private var artworkLookupTask: Task<Void, Never>?
    private(set) var hasArtworkKey = ArtworkCredentials.key() != nil
    var artworkChoice: ArtworkChoice?
    private var didLoad = false
    private var hasPlayback = false
    private var playbackToken = UUID()

    private(set) var games: [Game] = []
    private(set) var selection: Track?
    private(set) var isPlaying = false
    var playerTrack: Track? { hasPlayback ? selection : nil }
    private(set) var isChangingPlayback = false
    private(set) var isLoading = true
    private(set) var isImporting = false
    private(set) var elapsed: TimeInterval = 0
    var notice: Notice?
    private(set) var queue: [Track] = []
    private(set) var shuffleEnabled = false
    private var queuePosition: Int { queue.firstIndex(where: { $0.id == selection?.id }) ?? -1 }
    var canGoPrevious: Bool { selection != nil && (elapsed >= 3 || queuePosition > 0) }
    var canGoNext: Bool { queuePosition >= 0 && queuePosition + 1 < queue.count }

    func setShuffle(_ enabled: Bool, tracks: [Track]? = nil) async {
        guard !isChangingPlayback else { return }
        let source = tracks ?? albumTracks()
        guard !source.isEmpty else { return }
        shuffleEnabled = enabled
        if let tracks {
            queue = enabled ? tracks.shuffled() : tracks
            if let first = queue.first { await play(first) }
        } else if let selection {
            let remaining = source.filter { $0.id != selection.id }
            queue = enabled ? [selection] + remaining.shuffled() : source
        }
    }

    private func albumTracks() -> [Track] {
        guard let selection else { return [] }
        return games.first(where: { $0.name == selection.game })?.tracks
            .filter { $0.collection == selection.collection } ?? []
    }

    func previous() async {
        guard !isChangingPlayback, let selection, canGoPrevious else { return }
        if elapsed >= 3 {
            await play(selection, restarting: true)
        } else {
            await play(queue[queuePosition - 1])
        }
    }

    func next() async {
        guard !isChangingPlayback, canGoNext else { return }
        await play(queue[queuePosition + 1])
    }

    init(library: LibraryStore, audio: AudioPlayback) {
        self.library = library
        self.audio = audio
        let commands = MPRemoteCommandCenter.shared()
        commands.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == false { await self?.togglePlayback() } }
            return .success
        }
        commands.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == true { await self?.togglePlayback() } }
            return .success
        }
        commands.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in await self?.next() }
            return .success
        }
        commands.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in await self?.previous() }
            return .success
        }
    }

    func load() async {
        guard !didLoad else { return }
        didLoad = true
        defer { isLoading = false }
        if let folder = Bundle.main.url(forResource: "Super Mario World (EMU)", withExtension: nil) {
            do {
                let contents = try FileManager.default.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
                )
                if contents.contains(where: { $0.pathExtension.lowercased() == "spc" }) {
                    try await library.seedIfNeeded(from: folder)
                }
            } catch {
                showError("Coleção inicial indisponível", error)
            }
        }
        do {
            let tracks = try await refreshLibrary()
            if selection == nil {
                selection = tracks.first { $0.sourceName == "11a Overworld.spc" }
                queue = albumTracks()
            }
        } catch {
            showError("Biblioteca indisponível", error)
        }
    }

    func remove(_ tracks: [Track]) async {
        guard !isChangingPlayback else { return }
        let ids = Set(tracks.map(\.id))
        isChangingPlayback = true
        defer { isChangingPlayback = false }
        do {
            if let selection, ids.contains(selection.id) {
                playbackToken = UUID()
                await audio.stop()
                self.selection = nil
                isPlaying = false
                hasPlayback = false
                elapsed = 0
                updateNowPlaying()
            }
            try await library.removeTracks(ids: ids)
            queue.removeAll { ids.contains($0.id) }
            try await refreshLibrary()
        } catch {
            showError("Falha ao remover", error)
        }
    }

    func refreshFromCatalog() async {
        do {
            try await refreshLibrary()
        } catch {
            showError("Biblioteca indisponível", error)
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
            try await refreshLibrary()
            let imported = added == 1 ? "1 faixa adicionada" : "\(added) faixas adicionadas"
            let existing = duplicates == 1 ? "1 faixa já na biblioteca" : "\(duplicates) faixas já na biblioteca"
            notice = Notice(
                title: added > 0 ? "Importação concluída" : "Nenhuma faixa nova",
                message: "\(imported) · \(existing)",
                issues: issues
            )
        } catch {
            showError("Falha na importação", error)
        }
    }

    func play(_ track: Track, restarting: Bool = false) async {
        guard !isChangingPlayback else { return }
        if selection == track, hasPlayback, !restarting {
            if !isPlaying { await togglePlayback() }
            return
        }

        if !queue.contains(where: { $0.id == track.id }) {
            let source = games.first(where: { $0.name == track.game })?.tracks
                .filter { $0.collection == track.collection } ?? [track]
            queue = shuffleEnabled ? [track] + source.filter { $0.id != track.id }.shuffled() : source
        }
        isChangingPlayback = true
        defer { isChangingPlayback = false }
        let token = UUID()
        playbackToken = token

        do {
            let file = await library.mediaURL(for: track)
            try await audio.start(file: file, trackIndex: track.trackIndex) { [weak self] event in
                Task { @MainActor in self?.finished(event, token: token) }
            }
            guard playbackToken == token else { return }
            selection = track
            elapsed = 0
            hasPlayback = true
            isPlaying = true
            updateNowPlaying()
        } catch {
            selection = track
            elapsed = 0
            isPlaying = false
            hasPlayback = false
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            showError("Falha na reprodução", error)
        }
    }

    func togglePlayback() async {
        guard !isChangingPlayback, let selection else { return }
        if isPlaying {
            await pause()
        } else {
            guard hasPlayback else {
                await play(selection)
                return
            }
            isChangingPlayback = true
            defer { isChangingPlayback = false }
            do {
                try await audio.resume()
                if hasPlayback { isPlaying = true; updateNowPlaying() }
            } catch {
                showError("Falha na reprodução", error)
            }
        }
    }

    func setInForeground(_ inForeground: Bool) async {
        if inForeground { await updateElapsed() }
    }

    private func updateNowPlaying() {
        let center = MPNowPlayingInfoCenter.default()
        guard let selection else {
            center.nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: selection.title,
            MPMediaItemPropertyAlbumTitle: selection.game,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let url = artworkURL(for: selection), let image = UIImage(contentsOfFile: url.path) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { @Sendable size in
                guard size != image.size, size.width > 0, size.height > 0 else { return image }
                return image.preparingThumbnail(of: size) ?? image
            }
        }
        center.nowPlayingInfo = info
        let commands = MPRemoteCommandCenter.shared()
        commands.nextTrackCommand.isEnabled = canGoNext
        commands.previousTrackCommand.isEnabled = true
    }

    private func refreshNowPlayingArtwork() async {
        guard playerTrack != nil else { return }
        await updateElapsed()
        guard playerTrack != nil else { return }
        updateNowPlaying()
    }

    func updateElapsed() async {
        guard isPlaying, !isChangingPlayback else { return }
        let token = playbackToken
        let position = await audio.elapsed()
        if isPlaying, !isChangingPlayback, playbackToken == token { elapsed = position }
    }

    private func pause() async {
        isChangingPlayback = true
        defer { isChangingPlayback = false }
        let token = playbackToken
        let position = await audio.pause()
        guard playbackToken == token, hasPlayback else { return }
        elapsed = position
        isPlaying = false
        updateNowPlaying()
    }

    private func finished(_ event: AudioPlayback.Event, token: UUID) {
        guard playbackToken == token else { return }
        playbackToken = UUID()
        isPlaying = false
        hasPlayback = false
        switch event {
        case let .ended(position):
            elapsed = max(elapsed, position)
        case let .failed(reason):
            notice = Notice(title: "Falha na reprodução", message: reason)
        }
        updateNowPlaying()
    }

    @discardableResult
    private func refreshLibrary() async throws -> [Track] {
        let snapshot = try await library.snapshot()
        let previousArtwork = playerTrack.flatMap { artworkURL(for: $0) }
        let tracks = snapshot.tracks
        let metadata = snapshot.metadata
        let albums = snapshot.artworkAlbums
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
        artworkAlbumIDsByTrack = [:]
        artworkURLs = artworkURLs.filter { installed.contains($0.key) }
        for album in albums {
            for id in album.trackIDs { artworkAlbumIDsByTrack[id] = album.id }
            if let url = album.imageURL { artworkURLs[album.id] = url }
        }
        games = Dictionary(grouping: tracks, by: \.game).map { name, tracks in
            Game(name: name, tracks: tracks.sorted {
                $0.sourceName == $1.sourceName
                    ? $0.trackIndex < $1.trackIndex
                    : $0.sourceName.localizedStandardCompare($1.sourceName) == .orderedAscending
            }, metadata: tracks.compactMap { metadata[$0.id] }.first)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        scheduleArtworkLookups()
        if playerTrack.flatMap({ artworkURL(for: $0) }) != previousArtwork {
            await refreshNowPlayingArtwork()
        }
        return tracks
    }

    func artworkURL(for track: Track) -> URL? {
        artworkAlbumIDsByTrack[track.id].flatMap { artworkURLs[$0] }
    }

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
            notice = Notice(title: "Chave inválida", message: "Copie a chave das preferências do SteamGridDB.")
            return
        }
        do {
            try ArtworkCredentials.save(key)
            hasArtworkKey = true
            artworkAttempts.removeAll()
            scheduleArtworkLookups()
        } catch {
            showError("Não foi possível salvar a chave", error)
        }
    }

    func removeArtworkKey() {
        do {
            try ArtworkCredentials.remove()
            hasArtworkKey = false
            artworkChoice = nil
            artworkAttempts.removeAll()
        } catch {
            showError("Não foi possível remover a chave", error)
        }
    }

    func findArtwork(for track: Track) async {
        guard let album = artworkAlbums.first(where: { $0.trackIDs.contains(track.id) }) else { return }
        await fetchArtwork(for: album, interactive: true)
    }

    func isLookingUpArtwork(for track: Track) -> Bool {
        artworkAlbumIDsByTrack[track.id].map { artworkRequests.contains($0) } ?? false
    }

    func artworkPreview(for game: SteamGridDB.Game) async -> SteamGridDB.Preview? {
        guard let key = ArtworkCredentials.key(),
              let preview = try? await artworkSource.preview(for: game.id, key: key),
              ArtworkCredentials.key() == key else { return nil }
        return preview
    }

    private func fetchArtwork(for album: LibraryArtworkAlbum, interactive: Bool) async {
        guard let key = ArtworkCredentials.key(), artworkRequests.insert(album.id).inserted else { return }
        defer { artworkRequests.remove(album.id) }
        do {
            let match = ArtworkMatch(
                title: album.title, alternativeTitle: album.alternativeTitle,
                platform: album.platform, releaseDate: album.releaseDate
            )
            var candidates: [SteamGridDB.Game] = []
            var seen: Set<Int> = []
            for title in match.queries {
                guard ArtworkCredentials.key() == key else { return }
                let results = try await artworkSource.search(title, key: key)
                candidates.append(contentsOf: results.filter { seen.insert($0.id).inserted })
            }
            guard ArtworkCredentials.key() == key else { return }
            if let game = match.automaticCandidate(in: candidates) {
                try await downloadArtwork(for: game, album: album, key: key, interactive: interactive)
            } else if interactive, !candidates.isEmpty {
                artworkChoice = ArtworkChoice(album: album, games: match.rankedSuggestions(in: candidates))
            } else if interactive {
                notice = Notice(title: "Capa indisponível", message: "O SteamGridDB não encontrou este jogo.")
            }
        } catch {
            if interactive, ArtworkCredentials.key() == key { showError("Não foi possível buscar a capa", error) }
        }
    }

    func chooseArtwork(_ game: SteamGridDB.Game, grid: SteamGridDB.Grid?, for album: LibraryArtworkAlbum) async {
        guard let key = ArtworkCredentials.key(), artworkRequests.insert(album.id).inserted else { return }
        defer { artworkRequests.remove(album.id) }
        do {
            try await downloadArtwork(for: game, grid: grid, album: album, key: key, interactive: true)
        } catch {
            if ArtworkCredentials.key() == key { showError("Não foi possível baixar a capa", error) }
        }
    }

    private func downloadArtwork(
        for game: SteamGridDB.Game, grid: SteamGridDB.Grid? = nil,
        album: LibraryArtworkAlbum, key: String, interactive: Bool
    ) async throws {
        let jpeg: Data?
        if let grid {
            jpeg = try await artworkSource.artwork(from: grid)
        } else {
            jpeg = try await artworkSource.artwork(for: game.id, key: key)
        }
        guard ArtworkCredentials.key() == key else { return }
        guard let jpeg else {
            if interactive {
                notice = Notice(title: "Capa indisponível", message: "Este jogo não tem capa quadrada no SteamGridDB.")
            }
            return
        }
        guard let url = try await library.saveArtwork(jpeg, for: album.id),
              artworkAlbums.contains(where: { $0.id == album.id }) else { return }
        artworkURLs[album.id] = url
        if let track = playerTrack, artworkAlbumIDsByTrack[track.id] == album.id {
            await refreshNowPlayingArtwork()
        }
    }

    private func showError(_ title: String, _ error: Error) {
        notice = Notice(title: title, message: error.localizedDescription)
    }
}
