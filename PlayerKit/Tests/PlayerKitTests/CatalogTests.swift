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
    #expect(lookup.automaticCandidate(in: games)?.id == 2)
    #expect(lookup.rankedSuggestions(in: games).first?.id == 2)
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
    #expect(lookup.automaticCandidate(in: Array(games.prefix(2)))?.id == 1)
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
    #expect(lookup.automaticCandidate(in: candidates)?.id == 1)
    #expect(lookup.automaticCandidate(in: [candidates[2]]) == nil)

    let branded = ArtworkMatch(title: "Orion’s The Falcon Drift", alternativeTitle: nil, platform: "NES", releaseDate: nil)
    #expect(branded.automaticCandidate(in: [candidates[0]]) == nil)
}

private func decodeArtworkGames(_ json: String) throws -> [SteamGridDB.Game] {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode([SteamGridDB.Game].self, from: Data(json.utf8))
}

@Test func catalogEnablesOnlyConfiguredConsoles() throws {
    #expect(try CatalogConfiguration.load() == [.snes, .nes])
    let config = Data(#"{"version":1,"consoles":{"snes":false,"nes":true,"masterSystem":true}}"#.utf8)
    #expect(try CatalogConfiguration.parse(config) == [.nes, .masterSystem])
    let invalid = Data(#"{"version":1,"consoles":{"wii":true}}"#.utf8)
    #expect(throws: CatalogError.self) { try CatalogConfiguration.parse(invalid) }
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

@Test func existingLibraryMigratesAndKeepsCatalogIdentity() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let id = "zophar:/music/nintendo-snes-spc/example"
    try await MainActor.run {
        let schema = Schema(versionedSchema: LibrarySchema.self)
        let configuration = ModelConfiguration(schema: schema, url: dir.appending(path: "Library.store"))
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let record = LibrarySchema.TrackRecord(
            .init(id: "sample", title: "Track", game: "Game", collection: "Example", sourceName: "track.spc")
        )
        container.mainContext.insert(record)
        try container.mainContext.save()
    }
    let files = dir.appending(path: "Tracks")
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: false)
    try Data([1]).write(to: files.appending(path: "sample.spc"))

    let store = LibraryStore(root: dir)
    #expect(try await store.tracks().map(\.title) == ["Track"])
    try await store.linkCatalogAlbum(id, toLocalCollection: "Example")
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
