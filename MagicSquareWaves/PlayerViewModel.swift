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
    private enum PlaybackState {
        case idle, playing, paused, ended
    }

    private static let loopPreferenceKey = "playback.loopEnabled"

    struct Game: Identifiable, Equatable {
        let id: String
        let name: String
        let platform: String
        let tracks: [Track]
        let metadata: AlbumMetadata?
    }

    struct Removal {
        let albumID: String
        let trackID: String?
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
    @ObservationIgnored private var lastLibraryRevision = -1
    private var artworkURLs: [String: URL] = [:]
    private var artworkRequests: Set<String> = []
    @ObservationIgnored private var artworkAttempts: [String: LibraryArtworkAlbum] = [:]
    @ObservationIgnored private var artworkPriority: Set<String> = []
    @ObservationIgnored private var hasArtworkSnapshot = false
    @ObservationIgnored private var artworkLookupTask: Task<Void, Never>?
    private(set) var hasArtworkKey = ArtworkCredentials.key() != nil
    var artworkChoice: ArtworkChoice?
    private var didLoad = false
    private var playbackState = PlaybackState.idle
    private var hasPlayback: Bool { playbackState != .idle }
    private var playbackToken = UUID()
    @ObservationIgnored private var isStartingPlayback = false
    @ObservationIgnored private var pendingPlaybackEvent: AudioPlayback.Event?

    private(set) var games: [Game] = []
    private(set) var selection: Track?
    var isPlaying: Bool { playbackState == .playing }
    var didFinishPlayback: Bool { playbackState == .ended }
    var playerTrack: Track? { hasPlayback ? selection : nil }
    private var selectedAlbumID: String?
    var playingAlbumID: String? { hasPlayback ? selectedAlbumID : nil }
    private var selectedAlbum: Game? { games.first { $0.id == selectedAlbumID } }
    var currentAlbumTitle: String { selectedAlbum?.name ?? selection?.game ?? "" }
    var currentArtworkURL: URL? { selectedAlbumID.flatMap { artworkURLs[$0] } }
    private(set) var isChangingPlayback = false
    private(set) var isLoading = true
    private(set) var isImporting = false
    private(set) var elapsed: TimeInterval = 0
    var notice: Notice?
    private(set) var queue: [Track] = []
    private(set) var shuffleEnabled = false
    private(set) var loopEnabled = UserDefaults.standard.object(forKey: PlayerViewModel.loopPreferenceKey) as? Bool ?? true
    private var queuePosition: Int { queue.firstIndex(where: { $0.id == selection?.id }) ?? -1 }
    var canGoPrevious: Bool { selection != nil && (elapsed >= 3 || queuePosition > 0) }
    var canGoNext: Bool { queuePosition >= 0 && queuePosition + 1 < queue.count }

    func isShuffling(_ game: Game) -> Bool {
        shuffleEnabled && playingAlbumID == game.id
    }

    func toggleAlbumShuffle(_ game: Game) async {
        if isShuffling(game) {
            await togglePlayback()
        } else {
            let playlist = game.tracks.shuffled()
            guard let first = playlist.first, !isChangingPlayback else { return }
            await play(first, in: game.id, playlist: playlist)
        }
    }

    func setShuffle(_ enabled: Bool) {
        guard !isChangingPlayback, let selection, let album = selectedAlbum else { return }
        shuffleEnabled = enabled
        queue = enabled ? [selection] + album.tracks.filter { $0.id != selection.id }.shuffled() : album.tracks
        if hasPlayback { updateNowPlaying() }
    }

    func setLoopEnabled(_ enabled: Bool) {
        guard loopEnabled != enabled else { return }
        loopEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.loopPreferenceKey)
        Task { await audio.setLoopEnabled(loopEnabled) }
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

    func load(prepareCatalog: () async -> Void) async {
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
        await prepareCatalog()
        do {
            let tracks = try await refreshLibrary()
            if selection == nil {
                selection = tracks.first { $0.sourceName == "11a Overworld.spc" }
                if let selection, let album = games.first(where: { $0.tracks.contains(selection) }) {
                    selectedAlbumID = album.id
                    queue = album.tracks
                }
            }
        } catch {
            showError("Biblioteca indisponível", error)
        }
    }

    func remove(_ removal: Removal) async {
        guard !isChangingPlayback else { return }
        isChangingPlayback = true
        defer { isChangingPlayback = false }
        do {
            try await library.remove(albumID: removal.albumID, trackID: removal.trackID)
        } catch {
            showError("Falha ao remover", error)
        }
        await refreshFromCatalog()
    }

    private func clearSelection() async {
        playbackToken = UUID()
        selection = nil
        selectedAlbumID = nil
        playbackState = .idle
        elapsed = 0
        queue = []
        updateNowPlaying()
        await audio.stop()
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

    func play(
        _ track: Track, in albumID: String? = nil, restarting: Bool = false, playlist: [Track]? = nil
    ) async {
        guard !isChangingPlayback, let id = albumID ?? selectedAlbumID,
              let album = games.first(where: { $0.id == id }), album.tracks.contains(track) else { return }
        if selectedAlbumID == id, selection == track, hasPlayback, !restarting, playlist == nil {
            if !isPlaying { await togglePlayback() }
            return
        }

        let nextQueue: [Track]
        if let playlist {
            nextQueue = playlist
        } else if selectedAlbumID == id, queue.contains(where: { $0.id == track.id }) {
            nextQueue = queue
        } else {
            nextQueue = shuffleEnabled ? [track] + album.tracks.filter { $0.id != track.id }.shuffled() : album.tracks
        }
        isChangingPlayback = true
        isStartingPlayback = true
        defer {
            isStartingPlayback = false
            pendingPlaybackEvent = nil
            isChangingPlayback = false
        }
        let token = UUID()
        playbackToken = token

        do {
            let file = await library.mediaURL(for: track)
            try await audio.start(file: file, trackIndex: track.trackIndex, loopEnabled: loopEnabled) { [weak self] event in
                Task { @MainActor in self?.finished(event, token: token) }
            }
            guard playbackToken == token else { return }
            selection = track
            selectedAlbumID = id
            queue = nextQueue
            if playlist != nil { shuffleEnabled = true }
            elapsed = 0
            playbackState = .playing
            if let pendingPlaybackEvent {
                applyPlaybackEvent(pendingPlaybackEvent)
            } else {
                updateNowPlaying()
            }
        } catch {
            guard playbackToken == token else { return }
            selection = track
            selectedAlbumID = id
            queue = nextQueue
            elapsed = 0
            playbackState = .idle
            updateNowPlaying()
            showError("Falha na reprodução", error)
        }
    }

    func togglePlayback() async {
        guard !isChangingPlayback, let selection else { return }
        switch playbackState {
        case .playing:
            await pause()
        case .idle, .ended:
            await play(selection, restarting: true)
        case .paused:
            isChangingPlayback = true
            defer { isChangingPlayback = false }
            let token = playbackToken
            do {
                try await audio.resume()
                guard playbackToken == token else { return }
                playbackState = .playing
                updateNowPlaying()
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
        guard hasPlayback, let selection else {
            center.nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: selection.title,
            MPMediaItemPropertyAlbumTitle: currentAlbumTitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let url = currentArtworkURL, let image = UIImage(contentsOfFile: url.path) {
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
        playbackState = .paused
        updateNowPlaying()
    }

    private func finished(_ event: AudioPlayback.Event, token: UUID) {
        guard playbackToken == token else { return }
        if isStartingPlayback {
            pendingPlaybackEvent = event
        } else {
            applyPlaybackEvent(event)
        }
    }

    private func applyPlaybackEvent(_ event: AudioPlayback.Event) {
        playbackToken = UUID()
        switch event {
        case let .ended(position):
            playbackState = .ended
            elapsed = max(elapsed, position)
        case let .failed(reason):
            playbackState = .idle
            notice = Notice(title: "Falha na reprodução", message: reason)
        }
        updateNowPlaying()
    }

    @discardableResult
    private func refreshLibrary() async throws -> [Track] {
        let snapshot = try await library.snapshot()
        let tracks = snapshot.tracks
        guard snapshot.revision >= lastLibraryRevision else { return tracks }
        lastLibraryRevision = snapshot.revision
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
        artworkURLs = artworkURLs.filter { installed.contains($0.key) }
        for album in albums {
            if let url = album.imageURL { artworkURLs[album.id] = url }
        }
        let tracksByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        games = albums.map { album in
            let members = album.trackIDs.compactMap { tracksByID[$0] }.sorted {
                let order = $0.sourceName.localizedStandardCompare($1.sourceName)
                if order != .orderedSame { return order == .orderedAscending }
                if $0.trackIndex != $1.trackIndex { return $0.trackIndex < $1.trackIndex }
                return $0.id < $1.id
            }
            return Game(id: album.id, name: album.title, platform: album.platform, tracks: members, metadata: album.metadata)
        }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        if let selection {
            if let album = selectedAlbum, album.tracks.contains(selection) {
                let retained = Set(album.tracks.map(\.id))
                if shuffleEnabled {
                    queue.removeAll { !retained.contains($0.id) }
                    let queued = Set(queue.map(\.id))
                    queue += album.tracks.filter { !queued.contains($0.id) }.shuffled()
                } else {
                    queue = album.tracks
                }
                if hasPlayback { updateNowPlaying() }
            } else {
                await clearSelection()
            }
        }
        scheduleArtworkLookups()
        return tracks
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

    func findArtwork(forAlbumID id: String) async {
        guard let album = artworkAlbums.first(where: { $0.id == id }) else { return }
        await fetchArtwork(for: album, interactive: true)
    }

    func isLookingUpArtwork(forAlbumID id: String) -> Bool { artworkRequests.contains(id) }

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
        if playingAlbumID == album.id {
            await refreshNowPlayingArtwork()
        }
    }

    private func showError(_ title: String, _ error: Error) {
        notice = Notice(title: title, message: error.localizedDescription)
    }
}
