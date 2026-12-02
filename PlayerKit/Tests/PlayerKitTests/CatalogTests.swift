import Foundation
@testable import PlayerCatalog
@testable import PlayerStorage
import SwiftData
import Testing

@Test func artworkMatchesConsoleAndReleaseYearAfterNormalizingTitles() throws {
    let lookup = ArtworkMatch(title: "Little Mermaid, The", alternativeTitle: "Little Mermaid - Ningyo Hime",
                              platform: "NES / Famicom", releaseDate: "Jul 19th, 1991")
    #expect(lookup.queries.first == "The Little Mermaid")
    let games = try decodeArtworkGames("""
        [
          {"id":1,"name":"Disney’s The Little Mermaid (Game Boy)","release_date":678844800},
          {"id":2,"name":"The Little Mermaid","release_date":678844800},
          {"id":3,"name":"The Little Mermaid","release_date":741571200}
        ]
        """)
    #expect(lookup.automaticCandidate(in: games)?.id == "2")
    #expect(lookup.rankedSuggestions(in: games).first?.id == "2")
}

@Test func artworkNormalizesSuperscriptAndKeepsAmbiguousSuggestionsManual() throws {
    let lookup = ArtworkMatch(title: "Super Mario Bros. ³", alternativeTitle: nil,
                              platform: "NES", releaseDate: "1988")
    let games = try decodeArtworkGames("""
        [
          {"id":1,"name":"Super Mario Bros. 3 (Famicom)"},
          {"id":2,"name":"Super Mario Bros. 2"},
          {"id":3,"name":"Super Mario Bros. 3 (NES)"}
        ]
        """)
    #expect(lookup.queries == ["Super Mario Bros. 3"])
    #expect(lookup.automaticCandidate(in: Array(games.prefix(2)))?.id == "1")
    #expect(lookup.automaticCandidate(in: games) == nil)
}

@Test func artworkTreatsPossessivePrefixesUniformlyAndRequiresOtherEvidence() throws {
    let candidates = try decodeArtworkGames("""
        [
          {"id":1,"name":"Aster’s The Falcon Drift (NES)"},
          {"id":2,"name":"Orion’s The Falcon Drift (Game Boy)"},
          {"id":3,"name":"Studio’s The Falcon Drift"}
        ]
        """)
    let lookup = ArtworkMatch(title: "Falcon Drift, The", alternativeTitle: nil, platform: "NES", releaseDate: nil)
    #expect(lookup.automaticCandidate(in: candidates)?.id == "1")
    #expect(lookup.automaticCandidate(in: [candidates[2]]) == nil)

    let branded = ArtworkMatch(title: "Orion’s The Falcon Drift", alternativeTitle: nil, platform: "NES", releaseDate: nil)
    #expect(branded.automaticCandidate(in: [candidates[0]]) == nil)
}

private func decodeArtworkGames(_ json: String) throws -> [ArtworkGame] {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode([SteamGridDB.Game].self, from: Data(json.utf8)).map(\.artworkGame)
}

@Test func catalogEnablesOnlyConfiguredConsoles() throws {
    #expect(try CatalogConfiguration.load() == [.snes, .nes, .wii, .playstation, .nintendoDS])
    let config = Data(#"{"version":1,"consoles":{"snes":false,"nes":true,"masterSystem":true}}"#.utf8)
    #expect(try CatalogConfiguration.parse(config) == [.nes, .masterSystem])
    let invalid = Data(#"{"version":1,"consoles":{"wiiU":true}}"#.utf8)
    #expect(throws: CatalogError.self) { try CatalogConfiguration.parse(invalid) }
    let unknownRoot = Data(#"{"version":1,"consoles":{"snes":true},"other":true}"#.utf8)
    #expect(throws: CatalogError.self) { try CatalogConfiguration.parse(unknownRoot) }
    let empty = Data(#"{"version":1,"consoles":{}}"#.utf8)
    #expect(try CatalogConfiguration.parse(empty).isEmpty)
    #expect(CatalogConsole.allCases.filter(\.canImport) == [.snes, .nes, .wii, .playstation, .nintendoDS])
}

@Test func catalogPagesUseAlbumPathsAndNextPage() throws {
    let first = try ZopharSource.parsePage(catalogIndex, console: .snes, number: 1)
    #expect(first.hasNext)
    #expect(first.games.map(\.title) == ["Island", "Island"])
    #expect(first.games.map(\.id) == [
        "zophar:/music/nintendo-snes-spc/island",
        "zophar:/music/nintendo-snes-spc/island-alt",
    ])
    #expect(first.games.first?.alternativeTitle == "Island JP")
    #expect(first.games.first?.year == "1990")

    let global = try ZopharSource.parsePage(catalogIndex, console: nil, number: 1, enabled: [.snes, .nes])
    #expect(global.games.map(\.console) == [.snes, .snes, .nes])
    let nes = try ZopharSource.parsePage(catalogIndex, console: .nes, number: 2)
    #expect(nes.games.count == 1)
    #expect(!nes.hasNext)

    let empty = Data("""
    <div id="gamelistpage"><select><option>Super Nintendo</option></select>
    <p class="found_stats">Found 0 games with 0 tracks!</p></div>
    """.utf8)
    #expect(try ZopharSource.parsePage(empty, console: .snes, number: 1).games.isEmpty)
}

@Test func catalogAlbumReadsOriginalAndTrackMetadata() throws {
    let page = try ZopharSource.parsePage(catalogIndex, console: .snes, number: 1)
    let game = try #require(page.games.first)
    let album = try ZopharSource.parseAlbum(Data(albumHTML.utf8), game: game)
    #expect(album.game.id == game.id)
    #expect(album.releaseDate == "Nov 21st, 1990")
    #expect(album.publisher == "Example")
    #expect(album.archive?.lastPathComponent == "Island (EMU).zophar.zip")
    #expect(album.tracks.map(\.title) == ["Overworld", "Overworld (Looped)"])
    #expect(album.tracks.map(\.id) == [0, 1])
    let invalid = albumHTML.replacingOccurrences(of: "fi.zophar.net", with: "fi.zophar.net.example")
    #expect(try ZopharSource.parseAlbum(Data(invalid.utf8), game: game).archive == nil)
}

@Test(arguments: [false, true])
func existingLibraryMigratesAndKeepsCatalogIdentity(hasCatalogRecord: Bool) async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let id = "zophar:/music/nintendo-snes-spc/example"
    try await MainActor.run {
        let schema = Schema(versionedSchema: hasCatalogRecord ? CatalogLibrarySchema.self : LibrarySchema.self)
        let configuration = ModelConfiguration(schema: schema, url: dir.appending(path: "Library.store"))
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let record = LibrarySchema.TrackRecord(
            .init(id: "sample", title: "Track", game: "Game", collection: "Example", sourceName: "track.spc")
        )
        container.mainContext.insert(record)
        if hasCatalogRecord {
            container.mainContext.insert(CatalogLibrarySchema.CatalogRecord(externalID: id, trackIDs: ["sample"], issues: []))
        }
        try container.mainContext.save()
    }
    let files = dir.appending(path: "Tracks")
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: false)
    try Data([1]).write(to: files.appending(path: "sample.spc"))

    let store = LibraryStore(root: dir)
    #expect(try await store.tracks().map(\.title) == ["Track"])
    #expect(try await store.linkCatalogAlbum(id, toLocalCollection: "Example") == !hasCatalogRecord)
    let reopened = LibraryStore(root: dir)
    #expect(try await reopened.catalogAlbums()[id] == [])
}

private let catalogIndex = Data("""
<html><body>
<div class="pagination"><ul><li class="pagination-next"><a href="?page=2">Next</a></li></ul></div>
<table id="gamelist">
<tr><td class="name"><a href="/music/nintendo-snes-spc/island">Island</a><span class="alternative_names">Island JP</span></td><td class="year">1990</td></tr>
<tr><td class="name"><a href="/music/nintendo-snes-spc/island-alt">Island</a></td></tr>
<tr><td class="name"><a href="/music/nintendo-nes-nsf/island">Island</a></td></tr>
<tr><td class="name"><a href="https://example.com/music/nintendo-snes-spc/island">Untrusted</a></td></tr>
</table></body></html>
""".utf8)

private let albumHTML = """
<html><body>
<div id="music_info"><h2>Island</h2>
<p><span class="infoname">Release date:</span><span class="infodata"> Nov 21st, <a>1990</a></span></p>
<p><span class="infoname">Publisher:</span><span class="infodata">Example</span></p></div>
<div id="mass_download">
<a href="https://fi.zophar.net/soundfiles/island-mp3.zip">Download all files as MP3</a>
<a href="https://fi.zophar.net/soundfiles/Island%20%28EMU%29.zophar.zip">Download original music files (2 MB)</a>
</div>
<table id="tracklist">
<tr><td class="number">1.</td><td class="name">Overworld</td><td class="length">1:20</td></tr>
<tr><td class="number">1.</td><td class="name">Overworld (Looped)</td><td class="length">0:58</td></tr>
</table>
</body></html>
"""

@Test @MainActor func installedStatusConvergesWhenImportAndRemovalOverlap() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = LibraryStore(root: directory)
    let client = CatalogClient(library: store, provider: ZopharSource())
    let first = makeCatalogGame(.snes, slug: "first")
    let second = makeCatalogGame(.snes, slug: "second")
    let schema = Schema(versionedSchema: AlbumLibrarySchema.self)
    let configuration = ModelConfiguration(schema: schema, url: directory.appending(path: "Library.store"))
    let files = directory.appending(path: "Tracks")
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
    let container = try ModelContainer(for: schema, configurations: [configuration])
    for id in ["first", "second"] {
        let record = LibrarySchema.TrackRecord(
            .init(id: id, title: "Track", game: "Game", collection: id, sourceName: "track.spc")
        )
        container.mainContext.insert(record)
        try Data([1]).write(to: files.appending(path: id + ".spc"))
    }
    try container.mainContext.save()

    try await store.linkCatalogAlbum(first.id, toLocalCollection: "first")
    await client.refreshLibraryStatus()
    #expect(client.state(for: first) == .available(issues: []))
    try await store.removeTracks(ids: ["first"])
    let afterRemoval = try await store.catalogStatus()
    try await store.linkCatalogAlbum(second.id, toLocalCollection: "second")
    let afterImport = try await store.catalogStatus()

    client.applyLibraryStatus(afterImport)
    client.applyLibraryStatus(afterRemoval)
    #expect(client.state(for: first) == .ready)
    #expect(client.state(for: second) == .available(issues: []))
    #expect(client.canStart(makeCatalogAlbum(first)))
    #expect(!client.canStart(makeCatalogAlbum(second)))
    #expect(!client.canStart(makeCatalogAlbum(makeCatalogGame(.masterSystem))))
}

@Test @MainActor func catalogBrowseUsesScopeAndResetsPaginationOnNewQuery() async throws {
    let service = CatalogStub()
    let global = CatalogBrowseModel(service: service, console: nil, searchDelay: .zero)
    guard case .consoles = global.state else { Issue.record("Expected console grid"); return }
    await global.load(global.request)
    #expect(service.requests.isEmpty)

    global.search = "  Island "
    await global.load(global.request)
    global.nextPage()
    await global.load(global.request)
    let pageTwo = global.request
    global.search = "Island"
    #expect(global.request == pageTwo)
    global.search = "Other"
    await global.load(global.request)
    global.previousPage()
    #expect(service.requests == [
        .init(console: nil, query: "Island", number: 1),
        .init(console: nil, query: "Island", number: 2),
        .init(console: nil, query: "Other", number: 1),
    ])

    let scoped = CatalogBrowseModel(service: service, console: .nes, searchDelay: .zero)
    await scoped.load(scoped.request)
    scoped.search = "Island"
    await scoped.load(scoped.request)
    #expect(service.requests.suffix(2) == [
        .init(console: .nes, query: "", number: 1),
        .init(console: .nes, query: "Island", number: 1),
    ])
}

@Test @MainActor func catalogBrowseIgnoresSupersededResultsAndRetriesFailures() async {
    let service = CatalogStub()
    let model = CatalogBrowseModel(service: service, console: nil, searchDelay: .zero)
    let entered = AsyncStream.makeStream(of: Void.self)
    let release = AsyncStream.makeStream(of: Void.self)
    service.beforePage = { query in
        guard query == "First" else { return }
        entered.continuation.yield(())
        for await _ in release.stream { break }
    }
    model.search = "First"
    let staleRequest = model.request
    let oldLoad = Task { await model.load(staleRequest) }
    for await _ in entered.stream { break }
    model.search = "Second"
    await model.load(model.request)
    release.continuation.yield(())
    await oldLoad.value

    guard case let .results(page) = model.state else { Issue.record("Expected latest results"); return }
    #expect(page.games.first?.title == "Second")

    service.shouldFail = true
    model.search = "Third"
    await model.load(model.request)
    guard case .failure(_, canRetry: true) = model.state else { Issue.record("Expected retry"); return }
    service.shouldFail = false
    model.retryLoading()
    await model.load(model.request)
    guard case let .results(recovered) = model.state else { Issue.record("Expected recovered page"); return }
    #expect(recovered.games.first?.title == "Third")
}

@Test @MainActor func catalogAlbumLoadsAndDelegatesDownloadAndResume() async {
    let service = CatalogStub()
    let game = makeCatalogGame(.nes)
    let model = CatalogAlbumModel(service: service, game: game)
    service.shouldFail = true
    await model.load(model.request)
    guard case .failure = model.content else { Issue.record("Expected album error"); return }
    #expect(!model.canStartDownload)
    await model.load(model.request)
    #expect(service.albumRequests == 1)

    service.shouldFail = false
    model.retryLoading()
    await model.load(model.request)
    #expect(model.album?.game == game)
    await model.load(model.request)
    #expect(service.albumRequests == 2)
    #expect(model.canStartDownload)
    model.startDownload()
    #expect(service.downloads == 1)
    service.downloadState = .interrupted(message: "Offline", canResume: true)
    #expect(model.libraryAvailability == .absent)
    #expect(model.restorationError == nil)
    #expect(model.downloadHint == "Retoma o download interrompido.")
    model.startDownload()
    #expect(service.resumes == 1)
    service.downloadState = .interrupted(message: "Offline", canResume: false)
    model.startDownload()
    #expect(service.downloads == 2)
    service.canDownload = false
    model.startDownload()
    #expect(!model.canStartDownload)
    #expect(service.downloads == 2)
}

@Test @MainActor func catalogAlbumKeepsItsPendingLoadWhenTheViewTaskIsCancelled() async {
    let service = CatalogStub()
    let game = makeCatalogGame(.wii)
    let model = CatalogAlbumModel(service: service, game: game)
    let started = AsyncStream.makeStream(of: Bool.self)
    let finish = AsyncStream.makeStream(of: Bool.self)
    service.beforeAlbum = {
        started.continuation.yield(true)
        for await _ in finish.stream { break }
    }
    let firstAppearance = Task { await model.load(model.request) }
    for await _ in started.stream { break }
    firstAppearance.cancel()
    let returnToTab = Task { await model.load(model.request) }
    finish.continuation.yield(true)
    await firstAppearance.value
    await returnToTab.value
    #expect(service.albumRequests == 1)
    #expect(model.album?.game == game)
}

@Test @MainActor func catalogLetsAnOlderWiiImportRecoverItsPreviouslyUnsupportedAST() {
    let client = CatalogClient(library: LibraryStore(), provider: ZopharSource())
    let game = makeCatalogGame(.wii)
    let album = makeCatalogAlbum(game)
    let oldIssues = ["Song.AST — formato ainda indisponível."]
    #expect(client.availability(for: game) == .absent)
    client.applyLibraryStatus(CatalogLibraryStatus(revision: 1, albums: [game.id: oldIssues], restorableAlbums: [game.id]))
    #expect(client.state(for: game).issues == oldIssues)
    #expect(client.availability(for: game) == .needsRestoration)
    #expect(client.canStart(album))
    client.applyLibraryStatus(CatalogLibraryStatus(revision: 2, albums: [game.id: []]))
    #expect(client.availability(for: game) == .complete)
    #expect(!client.canStart(album))
}

@MainActor
private final class CatalogStub: CatalogServing {
    struct PageCall: Equatable {
        let console: CatalogConsole?
        let query: String
        let number: Int
    }

    var configurationError: String?
    var activeDownload: CatalogGame?
    var downloadState = CatalogDownloadState.ready
    var libraryAvailability = CatalogAlbumAvailability.absent
    var shouldFail = false
    var canDownload = true
    var downloads = 0
    var resumes = 0
    var requests: [PageCall] = []
    var beforePage: ((String) async -> Void)?
    var albumRequests = 0
    var beforeAlbum: (() async -> Void)?

    func page(console: CatalogConsole, query: String, number: Int) async throws -> CatalogPage {
        try await page(in: console, query: query, number: number)
    }

    func search(query: String, number: Int) async throws -> CatalogPage {
        try await page(in: nil, query: query, number: number)
    }

    private func page(in console: CatalogConsole?, query: String, number: Int) async throws -> CatalogPage {
        requests.append(PageCall(console: console, query: query, number: number))
        await beforePage?(query)
        if shouldFail { throw CatalogError.invalidPage }
        return CatalogPage(games: [makeCatalogGame(console ?? .snes, title: query)], number: number, hasNext: number == 1)
    }

    func album(for game: CatalogGame) async throws -> CatalogAlbum {
        albumRequests += 1
        await beforeAlbum?()
        if shouldFail { throw CatalogError.invalidPage }
        return makeCatalogAlbum(game)
    }

    func state(for game: CatalogGame) -> CatalogDownloadState { downloadState }

    func availability(for game: CatalogGame) -> CatalogAlbumAvailability { libraryAvailability }

    func canStart(_ album: CatalogAlbum) -> Bool { canDownload }

    func download(_ album: CatalogAlbum) { downloads += 1 }

    func resume(_ album: CatalogAlbum) { resumes += 1 }
}

private func makeCatalogGame(_ console: CatalogConsole, slug: String = "example", title: String = "Game") -> CatalogGame {
    let path = "/music/\(console.sourcePath)/\(slug)"
    return CatalogGame(id: "zophar:\(path)", title: title, alternativeTitle: nil, console: console, year: nil,
                       developer: nil, sourceURL: ZopharSource.site.appending(path: path))
}

private func makeCatalogAlbum(_ game: CatalogGame) -> CatalogAlbum {
    CatalogAlbum(game: game, releaseDate: nil, publisher: nil, rippedBy: nil, taggedBy: nil, tracks: [],
                 archive: URL(string: "https://fi.zophar.net/soundfiles/example.zip"))
}

@Test func catalogRecognizesWiiWithADedicatedArchiveProfile() throws {
    let config = Data(#"{"version":1,"consoles":{"snes":false,"wii":true}}"#.utf8)
    #expect(try CatalogConfiguration.parse(config) == [.wii])
    let page = try ZopharSource.parsePage(Data("""
        <table id="gamelist"><tr><td class="name"><a href="/music/nintendo-wii/sample">Sample</a></td></tr>
        <tr><td class="name"><a href="/music/nintendo-wii-u/sample">Sample U</a></td></tr></table>
        """.utf8), console: .wii, number: 1)
    #expect(page.games.map(\.console) == [.wii])
    #expect(page.games.map(\.id) == ["zophar:/music/nintendo-wii/sample"])
    #expect(CatalogConsole.wii.searchID == "14")
    #expect(try LibraryStore.archiveByteLimit(profile: CatalogConsole.wii.transferPolicy.profile) == 2_000_000_000)
    #expect(try LibraryStore.archiveByteLimit() == 32 << 20)
}

@Test func downloadChecksArchiveLimitAndAdditionalDiskSpace() throws {
    let limit = try LibraryStore.archiveByteLimit(profile: .largeArchive)
    try CatalogTransfer.checkSize(received: 0, expected: 2_000_000_000, resumedAt: 0, limit: limit, available: 2_000_000_000)
    #expect(throws: CatalogError.self) {
        try CatalogTransfer.checkSize(received: 0, expected: 2_000_000_001, resumedAt: 0, limit: limit, available: 3_000_000_000)
    }
    #expect(throws: ArchiveDiskSpace.Failure.insufficient) {
        try CatalogTransfer.checkSize(received: 0, expected: 888_546_686, resumedAt: 0, limit: limit, available: 800_000_000)
    }
    try CatalogTransfer.checkSize(
        received: 600_000_000, expected: 888_546_686, resumedAt: 600_000_000, limit: limit, available: 300_000_000
    )
    #expect(throws: ArchiveDiskSpace.Failure.insufficient) {
        try CatalogTransfer.checkSize(received: 41, expected: -1, resumedAt: 0, limit: limit, available: 40)
    }
}
