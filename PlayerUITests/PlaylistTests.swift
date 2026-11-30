import XCTest

final class PlaylistTests: XCTestCase {
    @MainActor
    func testNextCanAdvanceBetweenOccurrencesOfTheSameTrack() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let tab = app.tabBars.buttons["Playlists"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        app.buttons["add-playlist"].tap()

        let name = "Faixas repetidas " + UUID().uuidString.prefix(6)
        let title = app.textFields["playlist-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        title.typeText(name)
        app.buttons["Adicionar músicas"].tap()
        app.buttons["Faixas"].tap()
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Overworld")
        let track = app.buttons["playlist-picker-track-11a Overworld.spc"]
        try XCTSkipUnless(track.waitForExistence(timeout: 5), "Requires the local Super Mario World collection.")
        track.tap()
        track.tap()
        app.buttons["confirm-playlist-tracks"].tap()
        app.buttons["save-playlist"].tap()

        let card = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "playlist-card", name)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        let shuffle = app.buttons["play-playlist"]
        XCTAssertEqual(shuffle.label, "Reproduzir aleatoriamente")
        shuffle.tap()
        let rows = app.buttons.matching(identifier: "playlist-track")
        let first = rows.element(boundBy: 0)
        let second = rows.element(boundBy: 1)
        let current = rows.matching(NSPredicate(format: "value == %@", "Reproduzindo")).firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        let firstWasPlaying = (first.value as? String) == "Reproduzindo"
        XCTAssertEqual(shuffle.label, "Pausar reprodução aleatória")
        app.buttons["Próxima faixa"].firstMatch.tap()
        let next = firstWasPlaying ? second : first
        assertPlaying(next)
        XCTAssertTrue(shuffle.isEnabled)
        XCTAssertEqual(shuffle.label, "Pausar reprodução aleatória")
        shuffle.tap()
        XCTAssertTrue(shuffle.wait(for: \.label, toEqual: "Retomar reprodução aleatória", timeout: 10))
        shuffle.tap()
        assertPlaying(next)

        app.buttons["playlist-options"].tap()
        app.buttons["Editar playlist"].tap()
        let entries = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "playlist-edit-entry-"))
        XCTAssertTrue(entries.firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<2 {
            entries.firstMatch.swipeLeft()
            let delete = app.buttons.matching(NSPredicate(format: "label IN %@", ["Delete", "Apagar", "Remover"])).firstMatch
            XCTAssertTrue(delete.waitForExistence(timeout: 5))
            delete.tap()
        }
        app.buttons["save-playlist"].tap()
        XCTAssertTrue(app.buttons["playlist-options"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["open-now-playing"].exists)

        app.buttons["playlist-options"].tap()
        app.buttons["Remover playlist"].tap()
        app.alerts["Remover playlist?"].buttons["Remover"].tap()
        XCTAssertTrue(app.buttons["add-playlist"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["open-now-playing"].exists)
    }

    @MainActor
    func testManualPlaylistHonorsLoopAndNaturalEndPreferences() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-playback.loopEnabled", "YES", "-playback.advanceAfterTrack", "NO"]
        app.launch()
        app.tabBars.buttons["Playlists"].tap()
        app.buttons["add-playlist"].tap()
        let name = "Loop " + UUID().uuidString.prefix(6)
        let title = app.textFields["playlist-title"]
        title.tap()
        title.typeText(name)
        app.buttons["Adicionar músicas"].tap()
        app.buttons["Faixas"].tap()
        let logo = app.buttons["playlist-picker-track-01 Nintendo Logo.spc"]
        try XCTSkipUnless(logo.waitForExistence(timeout: 5), "Requires the one-second SPC from the reference collection.")
        logo.tap()
        logo.tap()
        app.buttons["confirm-playlist-tracks"].tap()
        app.buttons["save-playlist"].tap()
        let card = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "playlist-card", name)).firstMatch
        card.tap()
        let rows = app.buttons.matching(identifier: "playlist-track")
        let first = rows.element(boundBy: 0)
        let second = rows.element(boundBy: 1)
        first.tap()
        assertPlaying(first)
        let transport = app.buttons["mini-player-transport"]
        let stopped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Reproduzir'"), object: transport)
        XCTAssertEqual(XCTWaiter.wait(for: [stopped], timeout: 3), .timedOut)
        assertPlaying(first)

        for advance in [false, true] {
            app.terminate()
            app.launchArguments = ["-playback.loopEnabled", "NO", "-playback.advanceAfterTrack", advance ? "YES" : "NO"]
            app.launch()
            app.tabBars.buttons["Playlists"].tap()
            card.tap()
            first.tap()
            XCTAssertTrue(transport.wait(for: \.label, toEqual: "Reproduzir", timeout: 12))
            let selected = advance ? second : first
            XCTAssertEqual(selected.value as? String, "Selecionada no player")
            XCTAssertTrue(app.buttons["open-now-playing"].exists)
        }

        app.buttons["playlist-options"].tap()
        app.buttons["Remover playlist"].tap()
        app.alerts["Remover playlist?"].buttons["Remover"].tap()
    }

    @MainActor
    func testTimedPlaylistKeepsLoopUntilManualAdvance() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-playback.loopEnabled", "YES", "-playback.advanceAfterTrack", "YES"]
        app.launch()
        app.tabBars.buttons["Playlists"].tap()
        let card = app.buttons.matching(NSPredicate(
            format: "identifier == %@ AND label CONTAINS %@", "playlist-card", "Teste de loop cronológico"
        )).firstMatch
        try XCTSkipUnless(card.waitForExistence(timeout: 5), "Requires the timed playlist fixture in the app container.")
        card.tap()
        let rows = app.buttons.matching(identifier: "playlist-track")
        let first = rows.element(boundBy: 0)
        let second = rows.element(boundBy: 1)
        first.tap()
        assertPlaying(first)

        let nextPlaying = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "Reproduzindo"), object: second
        )
        XCTAssertEqual(XCTWaiter.wait(for: [nextPlaying], timeout: 3), .timedOut)
        assertPlaying(first)
        app.buttons["Próxima faixa"].firstMatch.tap()
        assertPlaying(second)
    }

    @MainActor
    private func assertPlaying(_ row: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Reproduzindo"), object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 10), .completed, file: file, line: line)
    }

    func testFullScreenPlaylistCreationAndRemoval() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let tab = app.tabBars.buttons["Playlists"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        let add = app.buttons["add-playlist"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()

        let title = app.textFields["playlist-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertFalse(tab.isHittable)
        XCTAssertTrue(app.buttons["Escolher capa da galeria"].exists)
        app.buttons["Adicionar músicas"].tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Jogos"].exists)
        XCTAssertTrue(app.buttons["Faixas"].exists)
        app.navigationBars.buttons["BackButton"].firstMatch.tap()

        let name = "Playlist de teste " + UUID().uuidString.prefix(6)
        title.tap()
        title.typeText(name)
        app.buttons["save-playlist"].tap()
        let card = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "playlist-card", name)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        app.buttons["playlist-options"].tap()
        app.buttons["Remover playlist"].tap()
        let alert = app.alerts["Remover playlist?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        alert.buttons["Remover"].tap()
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        XCTAssertFalse(card.exists)
    }
}
