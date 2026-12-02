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

    private enum ResumeState {
        case idle, resuming, pauseRequested
    }

    @ObservationIgnored private var resumeState = ResumeState.idle

    private let library: LibraryViewModel
    private let preferences: PlaybackPreferences
    private let mediaURL: (Track) async -> URL
    private let audio: AudioPlayback
    private let suggestionAudio = AudioPlayback()
    private var suggestionToken = UUID()

    func previewSuggestion(_ track: Track) async throws {
        guard !isChangingPlayback else { return }
        if hasPlayback { await pausePlayback() }
        guard !isChangingPlayback else { return }
        isChangingPlayback = true
        defer { isChangingPlayback = false }
        let token = UUID()
        suggestionToken = token
        let file = await mediaURL(track)
        guard suggestionToken == token else { return }
        try await suggestionAudio.start(
            file: file, trackIndex: track.trackIndex, loopEnabled: false, durationLimit: .fixed(20)
        ) { _ in }
        if suggestionToken != token { await suggestionAudio.stop() }
    }

    func stopSuggestion() async {
        suggestionToken = UUID()
        await suggestionAudio.stop()
    }
    private var playbackState = PlaybackState.idle
    private var hasPlayback: Bool { playbackState != .idle }
    private var playbackToken = UUID()
    @ObservationIgnored private var transportRevision: UInt64 = 0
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

    func isShuffling(_ playlist: SavedPlaylist) -> Bool {
        shuffleEnabled && playingPlaylistID == playlist.id
    }

    func toggleAlbumShuffle(_ game: LibraryGame) async {
        guard !isChangingPlayback else { return }
        if isShuffling(game) {
            await togglePlayback()
        } else {
            let items = albumQueue(game).shuffled()
            guard !items.isEmpty else { return }
            await start(items, at: 0, shuffled: true)
        }
    }

    func togglePlaylistShuffle(_ playlist: SavedPlaylist) async {
        guard !isChangingPlayback else { return }
        if isShuffling(playlist) {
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
        PlaylistOccurrence.resolve(playlist, games: games).compactMap(\.item)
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
        guard selection == nil, let album = games.first(where: { $0.tracks.contains { $0.id == track.id } }),
              let resolved = album.tracks.first(where: { $0.id == track.id }) else { return }
        selection = resolved
        selectedAlbumID = album.id
        queue = albumQueue(album)
        queuePosition = queue.firstIndex { $0.track.id == track.id } ?? -1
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
            let pending = pendingPlaybackEvent
            isStartingPlayback = false
            pendingPlaybackEvent = nil
            isChangingPlayback = false
            if let pending { applyPlaybackEvent(pending) }
        }
        let token = UUID()
        playbackToken = token
        do {
            await stopSuggestion()
            let file = await mediaURL(item.track)
            let duration = item.entry?.duration.map(AudioPlayback.DurationLimit.whenNotLooping)
            try await audio.start(file: file, trackIndex: item.track.trackIndex,
                                  loopEnabled: loopEnabled,
                                  durationLimit: duration, albumID: item.albumID) { [weak self] event in
                Task { @MainActor in self?.finished(event, token: token) }
            }
            guard playbackToken == token else { return }
            select(items, at: position, playlistID: playlistID, order: order, shuffled: shuffled)
            playbackState = .playing
            if pendingPlaybackEvent == nil {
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
        guard selection != nil else { return }
        if isPlaying || resumeState != .idle {
            await pausePlayback()
        } else {
            await resumePlayback()
        }
    }

    func resumePlayback() async {
        guard !isChangingPlayback, selection != nil else { return }
        switch playbackState {
        case .idle, .ended:
            await playQueued(at: queuePosition)
        case .paused, .playing:
            isChangingPlayback = true
            resumeState = .resuming
            defer {
                resumeState = .idle
                isChangingPlayback = false
            }
            let token = playbackToken
            do {
                if !isPlaying { await stopSuggestion() }
                guard playbackToken == token else { return }
                if resumeState == .pauseRequested {
                    await pauseEngine(token: token)
                    return
                }
                let update = try await audio.resume()
                guard playbackToken == token else { return }
                if resumeState == .pauseRequested {
                    await pauseEngine(token: token)
                } else if let update {
                    applyTransportUpdate(update)
                }
            } catch {
                guard playbackToken == token else { return }
                await pauseEngine(token: token)
                guard playbackToken == token, resumeState != .pauseRequested else { return }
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

    func pausePlayback() async {
        if resumeState != .idle {
            resumeState = .pauseRequested
            return
        }
        guard !isChangingPlayback, hasPlayback, playbackState != .ended else { return }
        isChangingPlayback = true
        defer { isChangingPlayback = false }
        await pauseEngine(token: playbackToken)
    }

    private func pauseEngine(token: UUID) async {
        let update = await audio.pause()
        guard playbackToken == token, let update else { return }
        applyTransportUpdate(update)
    }

    private func applyTransportUpdate(_ update: AudioPlayback.TransportUpdate) {
        guard update.revision > transportRevision else { return }
        transportRevision = update.revision
        elapsed = update.elapsed
        playbackState = update.isPlaying ? .playing : .paused
        updateNowPlaying()
    }

    private func finished(_ event: AudioPlayback.Event, token: UUID) {
        guard playbackToken == token else { return }
        if isStartingPlayback {
            if case let .transport(update) = event, let pendingPlaybackEvent {
                guard case let .transport(pending) = pendingPlaybackEvent, update.revision > pending.revision else { return }
            }
            pendingPlaybackEvent = event
        } else {
            applyPlaybackEvent(event)
        }
    }

    private func applyPlaybackEvent(_ event: AudioPlayback.Event) {
        switch event {
        case let .transport(update):
            applyTransportUpdate(update)
            return
        case let .ended(position):
            playbackToken = UUID()
            finishTrack(at: position, advance: advanceAfterTrack)
        case let .durationLimitReached(position):
            playbackToken = UUID()
            finishTrack(at: position, advance: true)
        case let .failed(reason):
            playbackToken = UUID()
            playbackState = .idle
            library.notices.show("Falha na reprodução", reason)
        }
        updateNowPlaying()
    }

    private func finishTrack(at position: TimeInterval, advance: Bool) {
        elapsed = max(elapsed, position)
        guard advance, canGoNext else {
            playbackState = .ended
            return
        }

        // Keep the transport in its current state while the next occurrence opens.
        let token = playbackToken
        Task {
            guard playbackToken == token else { return }
            guard !isChangingPlayback, canGoNext else {
                playbackState = .ended
                updateNowPlaying()
                return
            }
            await next()
        }
    }

    func reconcileLibrary() async {
        if playlistID != nil, queue.indices.contains(queuePosition) {
            let current = queue[queuePosition]
            let albums = Dictionary(uniqueKeysWithValues: games.map { game in
                (game.id, Dictionary(uniqueKeysWithValues: game.tracks.map { ($0.id, $0) }))
            })
            let refreshed: (PlaybackQueueItem) -> PlaybackQueueItem? = { item in
                albums[item.albumID]?[item.track.id].map {
                    PlaybackQueueItem(track: $0, albumID: item.albumID, entry: item.entry)
                }
            }
            queue = queue.compactMap(refreshed)
            playlistOrder = playlistOrder.compactMap(refreshed)
            if let current = refreshed(current), let position = queue.firstIndex(of: current) {
                queuePosition = position
                selection = current.track
                if hasPlayback { updateNowPlaying() }
            } else {
                await clearSelection()
            }
        } else if let selection {
            if let album = selectedAlbum, let current = album.tracks.first(where: { $0.id == selection.id }) {
                self.selection = current
                let ordered = albumQueue(album)
                if shuffleEnabled {
                    let byID = Dictionary(uniqueKeysWithValues: ordered.map { ($0.track.id, $0) })
                    queue = queue.compactMap { byID[$0.track.id] }
                    let queued = Set(queue.map { $0.track.id })
                    queue += ordered.filter { !queued.contains($0.track.id) }.shuffled()
                } else {
                    queue = ordered
                }
                queuePosition = queue.firstIndex { $0.track.id == selection.id } ?? -1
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
