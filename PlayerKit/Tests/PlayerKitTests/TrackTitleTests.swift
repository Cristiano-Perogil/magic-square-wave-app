import Foundation
@testable import PlayerCatalog
import PlayerDomain
import Testing
import TrackMetadata

@Test func titlesUseVerifiedFilenamesAndKeepAmbiguousTracksUnchanged() throws {
    let file = Track(id: "one", title: "arc_01", game: "Fixture", collection: nil, sourceName: "arc_01.ast")
    let conflict = Track(id: "two", title: "arc_02", game: "Fixture", collection: nil, sourceName: "arc_02.ast")
    let noMatch = Track(id: "three", title: "arc_03", game: "Fixture", collection: nil, sourceName: "arc_03.bns")
    let references = [
        TrackTitleReference(filename: "ARC_01.AST", title: "Main Theme"),
        TrackTitleReference(filename: "arc_02.ast", title: "Map"),
        TrackTitleReference(filename: "arc_02.ast", title: "Map (alternate)"),
        TrackTitleReference(filename: "arc_03.ast", title: "Credits")
    ]
    let titles = TrackTitleNormalizer.titles(for: .init(tracks: [file, conflict, noMatch]), references: references)
    #expect(titles == ["one": "Main Theme"])
    let renamed = file.withTitle(try #require(titles[file.id]))
    #expect(renamed.title == "Main Theme")
    #expect(renamed.sourceName == file.sourceName)
    #expect(renamed.storageName == file.storageName)
}

@Test func titleSourcesSeparateEditionsAndKeepColonsInTitles() throws {
    let html = """
        <div><h2><span id="Edition">Edition</span></h2><table>
        <tr><td>A &amp; B</td><td></td><td></td><td></td><td></td><td></td><td>arc_01</td></tr>
        </table><h2><span id="Sequel">Sequel</span></h2><table>
        <tr><td>Different song</td><td></td><td></td><td></td><td></td><td></td><td>arc_01</td></tr>
        </table></div>
        """
    let table = try TrackTitleCatalog.streamTable(Data(html.utf8), section: "Edition")
    #expect(table.map(\.filename) == ["arc_01.ast"])
    #expect(table.map(\.title) == ["A & B"])

    let text = Data("\u{FEFF}Fixture Wii\r\nmap.brstm : Map 1: Fields\r\n".utf8)
    let list = try TrackTitleCatalog.filenameList(text, edition: "Fixture Wii")
    #expect(list.map(\.title) == ["Map 1: Fields"])
    #expect(throws: (any Error).self) {
        try TrackTitleCatalog.filenameList(text, edition: "Fixture Wii II")
    }
}

@Test func titleNormalizerUsesNESIndicesAndPreservesNSFELabels() {
    let nsf = String(repeating: "a", count: 64)
    let nsfe = String(repeating: "b", count: 64)
    let tracks = [
        Track(id: "\(nsf)-0", title: "Faixa 1", game: "Fixture", collection: nil, sourceName: "game.nsf"),
        Track(id: "\(nsf)-1", title: "Faixa 2", game: "Fixture", collection: nil, sourceName: "game.nsf"),
        Track(id: "\(nsfe)-0", title: "Embedded tune", game: "Fixture", collection: nil, sourceName: "game.nsfe"),
        Track(id: "\(nsfe)-1", title: "Faixa 2", game: "Fixture", collection: nil, sourceName: "game.nsfe"),
        Track(id: "spc", title: "Embedded SPC", game: "Fixture", collection: nil, sourceName: "song.spc")
    ]
    let playlist = Data("""
        # The row order deliberately differs from the tune order.
        game.nsf::NSF,02,Dungeon, second floor,12
        game.nsf::NSF,$00,Title\\, intro,20
        game.nsf::NSF,0,Invalid
        game.nsfe::NSFE,02,Order differs
        """.utf8)
    let input = TrackTitleInput(tracks: tracks, embeddedTitleTrackIDs: ["\(nsfe)-0", "spc"], playlists: [playlist])
    let result = TrackTitleNormalizer.titles(for: input)
    #expect(result == ["\(nsf)-0": "Title, intro", "\(nsf)-1": "Dungeon, second floor", "\(nsfe)-0": "Embedded tune", "spc": "Embedded SPC"])
}

@Test func numberedSPCReferenceRequiresTheCompleteFilename() throws {
    let html = """
        <table class="tracklist">
        <tr class="track"><td class="tracknumber">Track:</td><td class="tracktitle">Title:</td></tr>
        <tr class="track"><td class="tracknumber">11a</td><td class="tracktitle">Main Theme</td></tr>
        </table>
        """
    let references = try TrackTitleCatalog.numberedSPCTable(Data(html.utf8))
    let matching = Track(id: "one", title: "Original", game: "Fixture", collection: nil, sourceName: "11a Main Theme.spc")
    let unrelated = Track(id: "two", title: "Original", game: "Fixture", collection: nil, sourceName: "11a Another Theme.spc")
    let titles = TrackTitleNormalizer.titles(for: .init(tracks: [matching, unrelated]), references: references)
    #expect(titles == ["one": "Main Theme"])
}
