import Foundation
import MediaDecoder
@testable import PlayerCatalog
import PlayerDomain
import PlayerStorage
import Synchronization
import Testing

private let wiiTestDirectory = ProcessInfo.processInfo.environment["MSW_WII_TEST_DIRECTORY"]
private let liveDownload = ProcessInfo.processInfo.environment["MSW_WII_TEST_LIVE_DOWNLOAD"] == "1"
private let galaxyArchive = ProcessInfo.processInfo.environment["MSW_GALAXY_TEST_ARCHIVE"]

@Test(.enabled(if: wiiTestDirectory != nil))
func realWiiCatalogAlbumImportsAllOriginalTracksAndLoops() async throws {
    let source = URL(fileURLWithPath: try #require(wiiTestDirectory), isDirectory: true)
    let pageData = try Data(contentsOf: source.appending(path: "search.html"))
    let page = try ZopharSource.parsePage(pageData, console: nil, number: 1, enabled: [.wii])
    let game = try #require(page.games.first { $0.id == "zophar:/music/nintendo-wii/new-super-mario-bros-wii" })
    let album = try ZopharSource.parseAlbum(Data(contentsOf: source.appending(path: "album.html")), game: game)
    #expect(album.canDownload)
    #expect(album.tracks.contains { $0.title == "athletic_lr.n.32" })
    let progress = Mutex<Int64>(0)
    let file: URL
    if liveDownload {
        let archive = try #require(album.archive)
        file = try await CatalogTransfer().download(
            archive, destination: ZopharSource.archives, limit: LibraryStore.archiveByteLimit(profile: .largeArchive), resumeData: nil,
            resourceTimeout: game.console.transferPolicy.timeout
        ) { bytes, _ in progress.withLock { $0 = max($0, bytes) } }
    } else {
        file = source.appending(path: "original.zip")
    }
    defer { if liveDownload { try? FileManager.default.removeItem(at: file) } }
    if liveDownload { #expect(progress.withLock { $0 } > 150 << 20) }

    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = LibraryStore(root: directory)
    let metadata = AlbumMetadata(
        title: game.title, releaseDate: album.releaseDate, manufacturer: album.publisher, platform: game.console.name
    )
    let report = try await store.importCatalogArchive(
        file, id: game.id, title: game.title, metadata: metadata, profile: .largeArchive, normalize: { input in
            try await TrackTitleCatalog().resolve(game: album.game, input: input)
        }
    )
    #expect(report.added == 90)
    #expect(report.issues.isEmpty)
    #expect(!report.titleNormalizationFailed)
    #expect(try await store.catalogAlbums()[game.id] == [])
    let reopened = LibraryStore(root: directory)
    let tracks = try await reopened.tracks()
    #expect(tracks.filter { $0.format == .brstm }.count == 88)
    #expect(tracks.filter { $0.format == .bns }.count == 2)

    let theme = try #require(tracks.first { $0.sourceName == "athletic_lr.n.32.brstm" })
    let titles = try #require(try await reopened.metadataByTrackID()[theme.id]?.trackTitles)
    #expect(titles.count == 88)
    #expect(titles[theme.id] == "Athletic Theme")
    try await verifyInstalledTitleRecovery(file: file, root: directory, game: game, metadata: metadata, expected: titles)

    let decoder = try MediaDecoder.open(await reopened.mediaURL(for: theme))
    try advance(decoder, frames: 315_392)
    let loop = try render(decoder, frames: 1_024)
    #expect(loop.contains { $0 != 0 })
    try advance(decoder, frames: 2_626_191 - 315_392 - 1_024)
    #expect(try render(decoder, frames: 1_024) == loop)
    #expect(!decoder.ended)

    let menu = try #require(tracks.first { $0.sourceName == "STRM_BGM_MENU.brstm" })
    let menuDecoder = try MediaDecoder.open(await reopened.mediaURL(for: menu))
    #expect(menuDecoder.outputSampleRate == 22_050)

    let banner = try #require(tracks.first { $0.sourceName == "sound.bns" })
    let bannerDecoder = try MediaDecoder.open(await reopened.mediaURL(for: banner))
    try advance(bannerDecoder, frames: 282_777)
    #expect(bannerDecoder.ended)
}

private func verifyInstalledTitleRecovery(
    file: URL, root: URL, game: CatalogGame, metadata: AlbumMetadata, expected: [String: String]
) async throws {
    let legacy = LibraryStore(root: root.appending(path: "Legacy"))
    _ = try await legacy.importCatalogArchive(file, id: game.id, title: game.title, metadata: metadata, profile: .largeArchive)
    let original = try #require(try await legacy.snapshot().artworkAlbums.first)
    let catalog = TrackTitleCatalog()
    let normalized = try await legacy.normalizeInstalledTitles(
        albumID: original.id, resolve: catalog.resolveInstalledTitles
    )
    #expect(normalized == .updated(expected.count))
    let updated = try #require(try await legacy.snapshot().artworkAlbums.first)
    let updatedMetadata = try #require(updated.metadata)
    #expect(updated.id == original.id)
    #expect(updated.trackIDs == original.trackIDs)
    #expect(updatedMetadata.trackTitles == expected)
}

@Test(.enabled(if: galaxyArchive != nil))
func realGalaxyArchiveImportsAllASTTracksAndKeepsTheirLoopBehavior() async throws {
    let file = URL(fileURLWithPath: try #require(galaxyArchive))
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = LibraryStore(root: directory)
    let id = "zophar:/music/nintendo-wii/super-mario-galaxy"
    let report = try await store.importCatalogArchive(file, id: id, title: "Super Mario Galaxy", profile: .largeArchive)
    #expect(report.added == 97)
    #expect(report.issues.isEmpty)
    let reopened = LibraryStore(root: directory)
    #expect(try await reopened.catalogAlbums()[id] == [])
    let tracks = try await reopened.tracks()
    #expect(tracks.filter { $0.format == .ast }.count == 96)
    #expect(tracks.filter { $0.format == .bns }.count == 1)

    for (name, loopStart, end) in [
        ("SMG_astrodome02_strm.ast", 822_670, 1_645_512),
        ("SMG_astrodome04_multi.ast", 411_536, 2_160_356),
    ] {
        let theme = try #require(tracks.first { $0.sourceName == name })
        let decoder = try MediaDecoder.open(await reopened.mediaURL(for: theme))
        #expect(decoder.outputSampleRate == 32_000)
        try advance(decoder, frames: loopStart)
        let loop = try render(decoder, frames: 1_024)
        #expect(loop.contains { $0 != 0 })
        try advance(decoder, frames: end - loopStart - 1_024)
        #expect(try render(decoder, frames: 1_024) == loop)
        #expect(!decoder.ended)
    }

    let intro = try #require(tracks.first { $0.sourceName == "SMG_ev_prolo04_strm.ast" })
    let finite = try MediaDecoder.open(await reopened.mediaURL(for: intro))
    try advance(finite, frames: 841_863)
    #expect(finite.ended)
}

private func advance(_ decoder: any StereoDecoder, frames: Int) throws {
    var samples = [Int16](repeating: 0, count: 4_096)
    var remaining = frames
    while remaining > 0 {
        let count = min(remaining, samples.count / 2)
        let rendered = try samples.withUnsafeMutableBufferPointer { buffer in
            try decoder.renderFrames(into: UnsafeMutableBufferPointer(rebasing: buffer.prefix(count * 2)))
        }
        try #require(rendered == count)
        remaining -= rendered
    }
}
