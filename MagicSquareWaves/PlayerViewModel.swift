import Foundation
import Observation
import PlayerAudio
import PlayerDomain
import PlayerStorage
import SwiftUI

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

    private let library: LibraryStore
    private let audio: AudioPlayback
    private var didLoad = false
    private var hasPlayback = false
    private var playbackToken = UUID()
    private var inForeground = true

    private(set) var games: [Game] = []
    private(set) var selection: Track?
    private(set) var isPlaying = false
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
        guard let selection, canGoPrevious else { return }
        if elapsed >= 3 {
            hasPlayback = false
            await play(selection)
        } else {
            await play(queue[queuePosition - 1])
        }
    }

    func next() async {
        guard canGoNext else { return }
        await play(queue[queuePosition + 1])
    }

    init(library: LibraryStore, audio: AudioPlayback) {
        self.library = library
        self.audio = audio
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

    func play(_ track: Track) async {
        guard !isChangingPlayback, inForeground else { return }
        if selection == track, hasPlayback {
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
        selection = track
        isPlaying = false
        hasPlayback = false
        elapsed = 0

        do {
            let file = await library.mediaURL(for: track)
            try await audio.start(file: file, trackIndex: track.trackIndex) { [weak self] event in
                Task { @MainActor in self?.finished(event, token: token) }
            }
            guard playbackToken == token else { return }
            hasPlayback = true
            if inForeground {
                isPlaying = true
            } else {
                elapsed = await audio.pause()
            }
        } catch {
            showError("Falha na reprodução", error)
        }
    }

    func togglePlayback() async {
        guard !isChangingPlayback, let selection else { return }
        if isPlaying {
            await pause()
        } else if inForeground {
            guard hasPlayback else {
                await play(selection)
                return
            }
            isChangingPlayback = true
            defer { isChangingPlayback = false }
            do {
                try await audio.resume()
                if inForeground, hasPlayback {
                    isPlaying = true
                } else if hasPlayback {
                    elapsed = await audio.pause()
                }
            } catch {
                showError("Falha na reprodução", error)
            }
        }
    }

    func setInForeground(_ inForeground: Bool) async {
        self.inForeground = inForeground
        if !inForeground, isPlaying, !isChangingPlayback { await pause() }
    }

    func updateElapsed() async {
        guard isPlaying else { return }
        let token = playbackToken
        let position = await audio.elapsed()
        if isPlaying, playbackToken == token { elapsed = position }
    }

    private func pause() async {
        isChangingPlayback = true
        defer { isChangingPlayback = false }
        let token = playbackToken
        let position = await audio.pause()
        guard playbackToken == token, hasPlayback else { return }
        elapsed = position
        isPlaying = false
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
    }

    @discardableResult
    private func refreshLibrary() async throws -> [Track] {
        let tracks = try await library.tracks()
        let metadata = try await library.metadataByTrackID()
        games = Dictionary(grouping: tracks, by: \.game).map { name, tracks in
            Game(name: name, tracks: tracks.sorted {
                $0.sourceName == $1.sourceName
                    ? $0.trackIndex < $1.trackIndex
                    : $0.sourceName.localizedStandardCompare($1.sourceName) == .orderedAscending
            }, metadata: tracks.compactMap { metadata[$0.id] }.first)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return tracks
    }

    private func showError(_ title: String, _ error: Error) {
        notice = Notice(title: title, message: error.localizedDescription)
    }
}
