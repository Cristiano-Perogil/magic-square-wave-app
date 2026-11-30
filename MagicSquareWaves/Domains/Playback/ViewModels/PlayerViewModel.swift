import Foundation
import Observation
import PlayerAudio
import PlayerDomain

@MainActor
@Observable
final class PlayerViewModel: SystemPlaybackControlling {
    private enum PlaybackState {
        case idle, playing, paused, ended
    }

    private let library: LibraryViewModel
    private let preferences: PlaybackPreferences
    private let mediaURL: (Track) async -> URL
    private let audio: AudioPlayback
    private let suggestionAudio = AudioPlayback()
    private var suggestionToken = UUID()

    func previewSuggestion(_ track: Track) async throws {
        guard !isChangingPlayback else { return }
        if isPlaying { await pause() }
        guard !isChangingPlayback else { return }
        isChangingPlayback = true
        defer { isChangingPlayback = false }
        let token = UUID()
        suggestionToken = token
        let file = await mediaURL(track)
        guard suggestionToken == token else { return }
        try await suggestionAudio.start(file: file, trackIndex: track.trackIndex, loopEnabled: false, maximumDuration: 20) { _ in }
        if suggestionToken != token { await suggestionAudio.stop() }
    }

    func stopSuggestion() async {
        suggestionToken = UUID()
        await suggestionAudio.stop()
    }
    private var playbackState = PlaybackState.idle
    private var hasPlayback: Bool { playbackState != .idle }
    private var playbackToken = UUID()
    @ObservationIgnored private var isStartingPlayback = false
    @ObservationIgnored private var pendingPlaybackEvent: AudioPlayback.Event?

    var games: [LibraryGame] { library.games }
    var artwork: LibraryArtworkModel { library.artwork }
    private(set) var selection: Track?
    var isPlaying: Bool { playbackState == .playing }
    var didFinishPlayback: Bool { playbackState == .ended }
    var playerTrack: Track? { hasPlayback ? selection : nil }
    private var selectedAlbumID: String?
    var playingAlbumID: String? { hasPlayback ? selectedAlbumID : nil }
    private var selectedAlbum: LibraryGame? { games.first { $0.id == selectedAlbumID } }
    var currentAlbumTitle: String { selectedAlbum?.name ?? selection?.game ?? "" }
    var currentArtworkURL: URL? { selectedAlbumID.flatMap { artwork.artworkURL(forAlbumID: $0) } }
    private(set) var isChangingPlayback = false
    private(set) var elapsed: TimeInterval = 0
    private var queue: [PlaybackQueueItem] = []
    private var playlistOrder: [PlaybackQueueItem] = []
    private var queuePosition = -1
    private var playlistID: UUID?
    var playingPlaylistID: UUID? { hasPlayback ? playlistID : nil }
    var playingEntryID: UUID? { hasPlayback && queue.indices.contains(queuePosition) ? queue[queuePosition].id : nil }
    private(set) var shuffleEnabled = false
    private(set) var loopEnabled: Bool
    private(set) var advanceAfterTrack: Bool
    var canGoPrevious: Bool { selection != nil && (elapsed >= 3 || queuePosition > 0) }
    var canGoNext: Bool { queuePosition >= 0 && queuePosition + 1 < queue.count }

    func isShuffling(_ game: LibraryGame) -> Bool {
        shuffleEnabled && playlistID == nil && playingAlbumID == game.id
    }

    func toggleAlbumShuffle(_ game: LibraryGame) async {
        if isShuffling(game) {
            await togglePlayback()
        } else {
            let items = albumQueue(game).shuffled()
            guard !items.isEmpty else { return }
            await start(items, at: 0, shuffled: true)
        }
    }

    func togglePlaylistShuffle(_ playlist: SavedPlaylist) async {
        if playlistID == playlist.id && shuffleEnabled && hasPlayback {
            await togglePlayback()
        } else {
            let order = playlistTracks(playlist)
            await start(order.shuffled(), at: 0, playlistID: playlist.id, order: order, shuffled: true)
        }
    }

    private func albumQueue(_ album: LibraryGame) -> [PlaybackQueueItem] {
        album.tracks.map { PlaybackQueueItem(track: $0, albumID: album.id) }
    }

    func playlistTracks(_ playlist: SavedPlaylist) -> [PlaybackQueueItem] {
        let albums = Dictionary(uniqueKeysWithValues: games.map {
            ($0.id, Dictionary(uniqueKeysWithValues: $0.tracks.map { ($0.id, $0) }))
        })
        return playlist.entries.compactMap { entry in
            guard let track = albums[entry.albumID]?[entry.trackID] else { return nil }
            return PlaybackQueueItem(track: track, albumID: entry.albumID, entry: entry)
        }
    }

    func play(_ playlist: SavedPlaylist, entryID: UUID? = nil) async {
        let order = playlistTracks(playlist)
        if playlistID == playlist.id, hasPlayback,
           entryID == playingEntryID || entryID == nil && !didFinishPlayback {
            await togglePlayback()
            return
        }
        let position = entryID.flatMap { id in order.firstIndex { $0.id == id } } ?? 0
        await start(order, at: position, playlistID: playlist.id, order: order, shuffled: false)
    }

    func stopPlaylist(_ id: UUID) async {
        guard playlistID == id else { return }
        await clearSelection()
    }

    func updatePlaylist(_ playlist: SavedPlaylist) async {
        while isChangingPlayback {
            try? await Task.sleep(for: .milliseconds(20))
            if Task.isCancelled { return }
        }
        guard playlistID == playlist.id, queue.indices.contains(queuePosition) else { return }
        let current = queue[queuePosition]
        let order = playlistTracks(playlist)
        guard order.contains(current) else {
            await clearSelection()
            return
        }
        playlistOrder = order
        if shuffleEnabled {
            let retained = Set(order.compactMap(\.id))
            queue.removeAll { item in item.id.map { !retained.contains($0) } ?? true }
            let existing = Set(queue.compactMap(\.id))
            queue += order.filter { item in item.id.map { !existing.contains($0) } ?? false }.shuffled()
        } else {
            queue = order
        }
        queuePosition = queue.firstIndex(of: current) ?? -1
        updateNowPlaying()
    }

    func setShuffle(_ enabled: Bool) {
        guard !isChangingPlayback, queue.indices.contains(queuePosition), let album = selectedAlbum else { return }
        let current = queue[queuePosition]
        let order = playlistID == nil ? albumQueue(album) : playlistOrder
        queue = enabled ? [current] + order.filter { $0 != current }.shuffled() : order
        queuePosition = queue.firstIndex(of: current) ?? -1
        shuffleEnabled = enabled
        if hasPlayback { updateNowPlaying() }
    }

    func setLoopEnabled(_ enabled: Bool) {
        guard loopEnabled != enabled else { return }
        loopEnabled = enabled
        preferences.loopEnabled = enabled
        Task { await audio.setLoopEnabled(loopEnabled) }
    }

    func setAdvanceAfterTrack(_ enabled: Bool) {
        advanceAfterTrack = enabled
        preferences.advanceAfterTrack = enabled
    }

    func previous() async {
        guard !isChangingPlayback, canGoPrevious else { return }
        await playQueued(at: elapsed >= 3 ? queuePosition : queuePosition - 1)
    }

    func next() async {
        guard !isChangingPlayback, canGoNext else { return }
        await playQueued(at: queuePosition + 1)
    }

    private func playQueued(at position: Int) async {
        await start(queue, at: position, playlistID: playlistID, order: playlistOrder, shuffled: shuffleEnabled)
    }

    init(
        library: LibraryViewModel, audio: AudioPlayback, preferences: PlaybackPreferences,
        mediaURL: @escaping (Track) async -> URL
    ) {
        self.library = library
        self.audio = audio
        self.preferences = preferences
        self.mediaURL = mediaURL
        loopEnabled = preferences.loopEnabled
        advanceAfterTrack = preferences.advanceAfterTrack
    }

    func prepareInitialSelection(_ track: Track) {
        guard selection == nil, let album = games.first(where: { $0.tracks.contains(track) }) else { return }
        selection = track
        selectedAlbumID = album.id
        queue = albumQueue(album)
        queuePosition = queue.firstIndex { $0.track == track } ?? -1
    }

    func performLibraryRemoval(_ remove: () async -> Void) async {
        guard !isChangingPlayback else { return }
        isChangingPlayback = true
        defer { isChangingPlayback = false }
        await remove()
    }

    private func clearSelection() async {
        playbackToken = UUID()
        selection = nil
        selectedAlbumID = nil
        playbackState = .idle
        elapsed = 0
        queue = []
        playlistOrder = []
        queuePosition = -1
        playlistID = nil
        updateNowPlaying()
        await audio.stop()
    }

    func play(_ track: Track, in albumID: String) async {
        guard !isChangingPlayback,
              let album = games.first(where: { $0.id == albumID }), album.tracks.contains(track) else { return }
        if playlistID == nil, selectedAlbumID == albumID, selection == track, hasPlayback {
            if !isPlaying { await togglePlayback() }
            return
        }
        let existingQueue = playlistID == nil && selectedAlbumID == albumID ? queue : []
        let nextQueue: [PlaybackQueueItem]
        if existingQueue.contains(where: { $0.track == track }) {
            nextQueue = existingQueue
        } else {
            let order = albumQueue(album)
            if shuffleEnabled, let current = order.first(where: { $0.track == track }) {
                nextQueue = [current] + order.filter { $0 != current }.shuffled()
            } else {
                nextQueue = order
            }
        }
        guard let position = nextQueue.firstIndex(where: { $0.track == track }) else { return }
        await start(nextQueue, at: position, shuffled: shuffleEnabled)
    }

    private func start(
        _ items: [PlaybackQueueItem], at position: Int, playlistID: UUID? = nil,
        order: [PlaybackQueueItem] = [], shuffled: Bool
    ) async {
        guard !isChangingPlayback, items.indices.contains(position) else { return }
        let item = items[position]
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
            await stopSuggestion()
            let file = await mediaURL(item.track)
            let duration = item.entry?.duration
            try await audio.start(file: file, trackIndex: item.track.trackIndex,
                                  loopEnabled: loopEnabled,
                                  maximumDuration: duration) { [weak self] event in
                Task { @MainActor in self?.finished(event, token: token) }
            }
            guard playbackToken == token else { return }
            select(items, at: position, playlistID: playlistID, order: order, shuffled: shuffled)
            playbackState = .playing
            if let pendingPlaybackEvent {
                applyPlaybackEvent(pendingPlaybackEvent)
            } else {
                updateNowPlaying()
            }
        } catch {
            guard playbackToken == token else { return }
            select(items, at: position, playlistID: playlistID, order: order, shuffled: shuffled)
            playbackState = .idle
            updateNowPlaying()
            showError("Falha na reprodução", error)
        }
    }

    private func select(_ items: [PlaybackQueueItem], at position: Int, playlistID: UUID?, order: [PlaybackQueueItem], shuffled: Bool) {
        selection = items[position].track
        selectedAlbumID = items[position].albumID
        queue = items
        queuePosition = position
        self.playlistID = playlistID
        playlistOrder = order
        shuffleEnabled = shuffled
        elapsed = 0
    }

    func togglePlayback() async {
        guard !isChangingPlayback, selection != nil else { return }
        switch playbackState {
        case .playing:
            await pause()
        case .idle, .ended:
            await playQueued(at: queuePosition)
        case .paused:
            isChangingPlayback = true
            defer { isChangingPlayback = false }
            let token = playbackToken
            do {
                await stopSuggestion()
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
        SystemMediaControls.publish(track: playerTrack, album: currentAlbumTitle, artworkURL: currentArtworkURL,
                                    elapsed: elapsed, isPlaying: isPlaying, canGoNext: canGoNext)
    }

    func refreshNowPlayingArtwork() async {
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
            finishTrack(at: position, advance: advanceAfterTrack)
        case let .durationLimitReached(position):
            finishTrack(at: position, advance: true)
        case let .failed(reason):
            playbackState = .idle
            library.notices.show("Falha na reprodução", reason)
        }
        updateNowPlaying()
    }

    private func finishTrack(at position: TimeInterval, advance: Bool) {
        playbackState = .ended
        elapsed = max(elapsed, position)
        guard advance, canGoNext else { return }

        let token = playbackToken
        Task {
            guard playbackToken == token, playbackState == .ended else { return }
            await next()
        }
    }

    func reconcileLibrary() async {
        if playlistID != nil, queue.indices.contains(queuePosition) {
            let current = queue[queuePosition]
            let albums = Dictionary(uniqueKeysWithValues: games.map { ($0.id, Set($0.tracks.map(\.id))) })
            queue.removeAll { albums[$0.albumID]?.contains($0.track.id) != true }
            playlistOrder.removeAll { albums[$0.albumID]?.contains($0.track.id) != true }
            if let position = queue.firstIndex(of: current) {
                queuePosition = position
                if hasPlayback { updateNowPlaying() }
            } else {
                await clearSelection()
            }
        } else if let selection {
            if let album = selectedAlbum, album.tracks.contains(selection) {
                let ordered = albumQueue(album)
                if shuffleEnabled {
                    let retained = Set(album.tracks.map(\.id))
                    queue.removeAll { !retained.contains($0.track.id) }
                    let queued = Set(queue.map { $0.track.id })
                    queue += ordered.filter { !queued.contains($0.track.id) }.shuffled()
                } else {
                    queue = ordered
                }
                queuePosition = queue.firstIndex { $0.track == selection } ?? -1
                if hasPlayback { updateNowPlaying() }
            } else {
                await clearSelection()
            }
        }
    }

    private func showError(_ title: String, _ error: Error) {
        library.notices.show(title, error.localizedDescription)
    }
}
