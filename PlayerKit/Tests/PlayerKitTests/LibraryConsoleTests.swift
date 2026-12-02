import PlayerCatalog
import PlayerDomain
import Testing

@Test func mixedAlbumKeepsItsDeclaredConsoleEvenWhenTheOtherTrackComesFirst() {
    let wiiTrack = Track(id: "wii-track", title: "Banner", game: "Compilation",
                         collection: nil, sourceName: "Banner.bns")
    let snesTrack = Track(id: "snes-track", title: "Theme", game: "Compilation",
                          collection: nil, sourceName: "Theme.spc")
    let album = LibraryGame(id: "mixed", name: "Compilation", platform: "Super Nintendo",
                            tracks: [wiiTrack, snesTrack], metadata: nil)

    #expect(album.console == .snes)
}

@Test func albumWithLegacyPlatformLabelUsesItsPlayableConsole() {
    let track = Track(id: "test-track", title: "Title", game: "Game", collection: nil, sourceName: "Title.minipsf")
    let album = LibraryGame(id: "test", name: "Game", platform: "PlayStation 1", tracks: [track], metadata: nil)

    #expect(album.console == .playstation)
}

@Test(arguments: CatalogConsole.allCases)
func catalogConsoleHasSharedPresentation(_ console: CatalogConsole) throws {
    let presentation = try #require(ConsolePresentation(rawValue: console.id))
    #expect(console.name == presentation.name)
    #expect(console.icon == presentation.icon)
}
