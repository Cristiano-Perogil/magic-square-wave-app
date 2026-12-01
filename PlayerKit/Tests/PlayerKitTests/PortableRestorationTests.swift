import PlayerDomain
@testable import PlayerStorage
import Testing

@Test func portableRestorationKeepsInstalledIDsWhenSharedMediaChanges() throws {
    let alreadyInstalled = portableTrack("old-1", "Field.mini2sf")
    let missing = portableTrack("old-2", "Title.mini2sf")
    let revisedField = portableTrack("new-0", "field.MINI2SF")
    let revisedTitle = portableTrack("new-5", "Title.mini2sf")
    let bonus = portableTrack("new-1", "Bonus.mini2sf")
    let result = try CatalogRestoration.reconcile(
        for: [missing.id], expected: [alreadyInstalled.id, missing.id],
        knownNames: [alreadyInstalled.id: alreadyInstalled.sourceName, missing.id: missing.sourceName],
        incoming: [revisedField, revisedTitle, bonus]
    )

    #expect(result.aliases == [missing.id: revisedTitle.id])
    #expect(result.retained == [revisedField.id: alreadyInstalled.id])
}

@Test func portableRestorationRejectsAmbiguousReplacementsOfInstalledTracks() {
    #expect(throws: ImportError.incompleteRestoration) {
        try CatalogRestoration.reconcile(
            for: [], expected: ["old-1"], knownNames: ["old-1": "Field.minipsf"],
            incoming: [portableTrack("new-1", "Field.minipsf"), portableTrack("new-2", "Field.minipsf")]
        )
    }
}

private func portableTrack(_ id: String, _ filename: String) -> Track {
    Track(id: id, title: filename, game: "Fixture", collection: nil, sourceName: filename)
}
