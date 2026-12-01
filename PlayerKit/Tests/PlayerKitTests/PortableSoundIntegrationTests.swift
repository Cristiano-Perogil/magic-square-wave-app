import Foundation
import MediaDecoder
import PlayerAudio
@testable import PlayerCatalog
import PlayerDomain
import PlayerStorage
import Testing

private let portableSoundFixtures = ProcessInfo.processInfo.environment["MSW_PORTABLE_SOUND_FIXTURES"]

@Test func portableSoundRejectsMissingLibrariesBeforeCreatingAnEmulator() throws {
    let mini = emptyPortableSound(version: 0x24, library: "missing.2sflib")
    let set = try PortableSoundSet(members: ["Library/track.mini2sf": mini], version: 0x24)
    #expect(throws: MediaDecodeError.missingSoundLibrary) { try MediaDecoder.open(set, trackIndex: 0) }
    #expect(throws: MediaDecodeError.missingSoundLibrary) { try MediaDecoder.open(mini, as: .mini2sf) }
}

@Test(arguments: ["../base.psflib", "/base.psflib", "base.psflib"])
func portableSoundRejectsEscapingAndCyclicReferences(library: String) throws {
    let mini = emptyPortableSound(version: 1, library: library)
    let set = try PortableSoundSet(members: ["track.minipsf": mini, "base.psflib": mini], version: 1)
    #expect(throws: MediaDecodeError.invalidFile) { try MediaDecoder.open(set, trackIndex: 0) }
}

@Test(.enabled(if: portableSoundFixtures != nil))
func realPortableSoundAlbumsImportAndReopenTheirSharedMedia() async throws {
    let fixtures = URL(fileURLWithPath: try #require(portableSoundFixtures), isDirectory: true)
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let details = try await portableCatalogReference()
    let store = LibraryStore(root: root)
    let dsReport = try await store.importCatalogArchive(
        fixtures.appending(path: "ds.zip"), id: details.game.id, title: details.game.title, profile: .standard
    )
    #expect(dsReport.added == 98)
    #expect(dsReport.issues.isEmpty)
    let psReport = try await store.importFile(fixtures.appending(path: "tarzan.7z"))
    #expect(psReport.added == 20)
    #expect(psReport.issues.isEmpty)

    let reopened = LibraryStore(root: root)
    let snapshot = try await reopened.snapshot()
    let tracks = try await reopened.tracks()
    let dsTracks = tracks.filter { $0.format == .mini2sf }
    let psTracks = tracks.filter { $0.format == .psf }
    #expect(Set(dsTracks.map(\.storageName)).count == 1)
    #expect(Set(psTracks.map(\.storageName)).count == 20)

    let title = try #require(dsTracks.first { $0.title == "Title Screen" })
    let tarzan = try #require(psTracks.first { $0.title == "Main Menu (Two Worlds)" })
    let playlistEntries = try [tarzan, title, tarzan].map { track in
        let album = try #require(snapshot.artworkAlbums.first { $0.trackIDs.contains(track.id) })
        return PlaylistEntry(albumID: album.id, trackID: track.id, duration: 0.05)
    }
    let playlist = SavedPlaylist(title: "Portable formats", entries: playlistEntries)
    let playlistStore = PlaylistStore(directory: root.appending(path: "Playlists"))
    try await playlistStore.save(playlist)
    let saved = try #require(try await playlistStore.playlists().first)
    for entry in saved.entries {
        let track = try #require(tracks.first { $0.id == entry.trackID })
        let decoder = try MediaDecoder.open(await reopened.mediaURL(for: track), trackIndex: track.trackIndex)
        #expect(decoder.outputSampleRate == 44_100)
        #expect(decoder.willLoop)
        #expect(try hasSignal(decoder, within: 88_200))
        #expect(!decoder.ended)
        decoder.loopEnabled = false
        #expect(!decoder.willLoop)
    }

    try await verifyOneShot(in: dsTracks, store: reopened)
    try await verifyPlayStationHeadroom(tarzan, store: reopened)
    if ProcessInfo.processInfo.environment["MSW_PORTABLE_AUDIO_GRAPH"] == "1" {
        try await verifyPlaylistCues([tarzan, title], store: reopened)
    }

    let shared = await reopened.mediaURL(for: title)
    try await reopened.removeTracks(ids: [title.id])
    #expect(FileManager.default.fileExists(atPath: shared.path))
    try await reopened.removeTracks(ids: Set(dsTracks.map(\.id)))
    #expect(!FileManager.default.fileExists(atPath: shared.path))
}

private func portableCatalogReference() async throws -> CatalogAlbum {
    let source = ZopharSource()
    let dsPage = try await source.page(console: .nintendoDS, query: "New Super Mario Bros.", number: 1)
    let game = try #require(dsPage.games.first { $0.sourceURL.lastPathComponent == "new-super-mario-bros" })
    let details = try await source.album(for: game)
    #expect(details.canDownload)
    #expect(details.tracks.count == 98)
    let psPage = try await source.page(console: .playstation, query: "Crash Bandicoot", number: 1)
    #expect(psPage.games.contains { $0.sourceURL.lastPathComponent == "crash-bandicoot" })
    return details
}

private func verifyOneShot(in tracks: [Track], store: LibraryStore) async throws {
    let oneShot = try #require(tracks.first { $0.title == "Get Star Coin" })
    let effect = try MediaDecoder.open(await store.mediaURL(for: oneShot), trackIndex: oneShot.trackIndex)
    #expect(try hasSignal(effect, within: 44_100 * 2))
    try advance(effect, upTo: 44_100 * 6)
    #expect(effect.ended)
}

private func verifyPlayStationHeadroom(_ track: Track, store: LibraryStore) async throws {
    let file = await store.mediaURL(for: track)
    let before = try Data(contentsOf: file)
    let decoder = try MediaDecoder.open(file, trackIndex: track.trackIndex)
    var rendered = 0
    var lower = 0
    var upper = 0
    var samples = [Int16](repeating: 0, count: 4_096)
    let limit = decoder.outputSampleRate * 20
    while rendered < limit {
        let count = try samples.withUnsafeMutableBufferPointer { try decoder.renderFrames(into: $0) }
        guard count > 0 else { break }
        rendered += count
        for sample in samples.prefix(count * 2) {
            lower = min(lower, Int(sample))
            upper = max(upper, Int(sample))
        }
    }
    #expect(rendered >= limit)
    #expect(lower < 0 && upper > 0)
    let peak = max(-lower, upper)
    #expect((PlaybackPeakHeadroom.sampleCeiling - 1...PlaybackPeakHeadroom.sampleCeiling).contains(peak))
    let unchanged = try Data(contentsOf: file) == before
    #expect(unchanged)
}

private func verifyPlaylistCues(_ tracks: [Track], store: LibraryStore) async throws {
    let audio = AudioPlayback()
    for track in tracks {
        let file = await store.mediaURL(for: track)
        let cue = 0.05
        try await audio.start(file: file, trackIndex: track.trackIndex, durationLimit: .whenNotLooping(cue)) { _ in }
        try await Task.sleep(for: .milliseconds(500))
        #expect(await audio.elapsed() > cue)
        await audio.stop()

        let events = AsyncStream.makeStream(of: AudioPlayback.Event.self)
        try await audio.start(file: file, trackIndex: track.trackIndex, loopEnabled: false,
                              durationLimit: .whenNotLooping(cue)) { event in
            events.continuation.yield(event)
            events.continuation.finish()
        }
        let completion = await withTaskGroup(of: AudioPlayback.Event?.self) { group in
            group.addTask {
                for await event in events.stream { return event }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(3))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        await audio.stop()
        if case let .durationLimitReached(seconds) = completion {
            #expect(abs(seconds - cue) < 0.001)
        } else {
            Issue.record("Expected the playlist cue to end the track with looping disabled.")
        }
    }
}

private func emptyPortableSound(version: UInt8, library: String) -> Data {
    var data = Data([80, 83, 70, version])
    data.append(Data(count: 12))
    data.append(contentsOf: "[TAG]_lib=\(library)\n".utf8)
    return data
}

private func hasSignal(_ decoder: any StereoDecoder, within limit: Int) throws -> Bool {
    var samples = [Int16](repeating: 0, count: 4_096)
    var rendered = 0
    while rendered < limit {
        let count = try samples.withUnsafeMutableBufferPointer { try decoder.renderFrames(into: $0) }
        if samples.prefix(count * 2).contains(where: { $0 != 0 }) { return true }
        guard count > 0 else { return false }
        rendered += count
    }
    return false
}

private func advance(_ decoder: any StereoDecoder, upTo limit: Int) throws {
    var samples = [Int16](repeating: 0, count: 4_096)
    var rendered = 0
    while rendered < limit, !decoder.ended {
        let count = try samples.withUnsafeMutableBufferPointer { try decoder.renderFrames(into: $0) }
        guard count > 0 else { return }
        rendered += count
    }
}
