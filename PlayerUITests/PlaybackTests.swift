import CryptoKit
import XCTest

final class PlaybackTests: XCTestCase {
    @MainActor
    func testAlbumShuffleButtonPausesAndResumesTheSameTrack() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let game = seedAlbum(in: app)
        XCTAssertTrue(game.waitForExistence(timeout: 25))
        game.tap()
        let shuffle = app.buttons["album-shuffle-transport"]
        XCTAssertTrue(shuffle.wait(for: \.label, toEqual: "Reproduzir aleatoriamente", timeout: 10))
        shuffle.tap()
        XCTAssertTrue(shuffle.wait(for: \.label, toEqual: "Pausar reprodução aleatória", timeout: 10))

        let miniPlayer = app.buttons["open-now-playing"]
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))
        let playingTrack = miniPlayer.label
        shuffle.tap()
        XCTAssertTrue(shuffle.wait(for: \.label, toEqual: "Retomar reprodução aleatória", timeout: 10))
        shuffle.tap()
        XCTAssertTrue(shuffle.wait(for: \.label, toEqual: "Pausar reprodução aleatória", timeout: 10))
        XCTAssertEqual(miniPlayer.label, playingTrack)
    }

    @MainActor
    func testNowPlayingAlbumOpensCurrentTrackInLibrary() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let game = seedAlbum(in: app)
        XCTAssertTrue(game.waitForExistence(timeout: 25))
        game.tap()
        let track = app.buttons["track-11a Overworld.spc"]
        for _ in 0..<8 where !track.isHittable { app.swipeUp() }
        XCTAssertTrue(track.isHittable)
        track.tap()
        let miniPlayer = app.buttons["open-now-playing"]
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))

        app.tabBars.buttons["Catálogo"].tap()
        miniPlayer.tap()
        let album = app.buttons["now-playing-album"]
        XCTAssertTrue(album.waitForExistence(timeout: 10))
        album.tap()
        XCTAssertTrue(track.waitForExistence(timeout: 10))
        XCTAssertTrue(track.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertFalse(album.exists)
        XCTAssertTrue(app.buttons["album-shuffle-transport"].exists)
    }

    @MainActor
    func testMiniPlayerStaysVisibleWhilePaused() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let miniPlayer = app.buttons["open-now-playing"]
        XCTAssertFalse(miniPlayer.waitForExistence(timeout: 5))
        let game = seedAlbum(in: app)
        XCTAssertTrue(game.waitForExistence(timeout: 25))
        game.tap()
        let track = app.buttons["track-11a Overworld.spc"]
        for _ in 0..<5 where !track.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(track.isHittable)
        track.tap()
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 12))
        miniPlayer.tap()
        let play = app.buttons["now-playing-transport"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        app.buttons["Próxima faixa"].firstMatch.tap()
        let title = app.descendants(matching: .any)["now-playing-title"].firstMatch
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Overworld (Yoshi)", timeout: 10))
        XCTAssertEqual(play.label, "Pausar")
        play.tap()
        XCTAssertTrue(play.wait(for: \.label, toEqual: "Reproduzir", timeout: 10))
        play.tap()
        XCTAssertTrue(play.wait(for: \.label, toEqual: "Pausar", timeout: 10))
        play.tap()
        XCTAssertTrue(play.wait(for: \.label, toEqual: "Reproduzir", timeout: 10))
        app.buttons["close-now-playing"].tap()
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))
        let miniTransport = app.buttons["mini-player-transport"]
        XCTAssertTrue(miniTransport.wait(for: \.label, toEqual: "Reproduzir", timeout: 10))
        miniTransport.tap()
        XCTAssertTrue(miniTransport.wait(for: \.label, toEqual: "Pausar", timeout: 10))
        miniTransport.tap()
        XCTAssertTrue(miniTransport.wait(for: \.label, toEqual: "Reproduzir", timeout: 10))
        miniTransport.tap()
        XCTAssertTrue(miniTransport.wait(for: \.label, toEqual: "Pausar", timeout: 10))

        XCTAssertFalse(app.buttons["Remover álbum"].exists)
        app.buttons["album-options"].tap()
        let removeAlbum = app.buttons["Remover álbum"]
        XCTAssertTrue(removeAlbum.waitForExistence(timeout: 5))
        removeAlbum.tap()
        XCTAssertTrue(app.staticTexts["Remover da biblioteca?"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Remover"].isHittable)
        XCTAssertTrue(app.buttons["Cancelar"].isHittable)
    }

    @MainActor
    func testFiniteWiiTrackKeepsPlayerOpenAndCanBeReplayed() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let game = album(in: app, catalogID: "test:/finite-wii")
        try XCTSkipUnless(game.waitForExistence(timeout: 5), "Requires the synthetic finite Wii album.")
        game.tap()
        let track = app.buttons["track-Teste de fim.bns"]
        XCTAssertTrue(track.waitForExistence(timeout: 10))
        track.tap()

        let miniPlayer = app.buttons["open-now-playing"]
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 12))
        miniPlayer.tap()
        let play = app.buttons["now-playing-transport"]
        XCTAssertTrue(play.wait(for: \.label, toEqual: "Reproduzir", timeout: 12))
        let indicator = app.descendants(matching: .any)["playback-indicator"].firstMatch
        XCTAssertEqual(indicator.value as? String, "Concluída")
        XCTAssertTrue(app.buttons["close-now-playing"].isHittable)

        play.tap()
        XCTAssertTrue(play.wait(for: \.label, toEqual: "Pausar", timeout: 5))
        XCTAssertTrue(play.wait(for: \.label, toEqual: "Reproduzir", timeout: 12))
        app.buttons["close-now-playing"].tap()
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))
        XCTAssertEqual(track.value as? String, "Concluída")
    }

    @MainActor
    func testAlbumWithoutTitleReferenceStillOffersNormalization() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let game = album(in: app, catalogID: "test:/finite-wii")
        try XCTSkipUnless(game.waitForExistence(timeout: 5), "Requires the synthetic finite Wii album.")
        game.tap()
        app.buttons["album-options"].tap()
        app.buttons["Normalizar nomes das faixas"].tap()

        let alert = app.alerts["Não foi possível normalizar os nomes"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        alert.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["track-Teste de fim.bns"].exists)
    }

    @MainActor
    func testNaturalEndAdvancesOnlyWhenEnabledInAlbum() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        for advance in [false, true] {
            app.launchArguments = ["-playback.loopEnabled", "NO", "-playback.advanceAfterTrack", advance ? "YES" : "NO"]
            app.launch()
            let album = seedAlbum(in: app)
            try XCTSkipUnless(album.waitForExistence(timeout: 8), "Requires the local Super Mario World collection.")
            album.tap()
            let first = app.buttons["track-01 Nintendo Logo.spc"]
            first.tap()
            let expected = advance ? app.buttons["track-02 Title.spc"] : first
            let state = advance ? "Reproduzindo" : "Concluída"
            let reached = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", state), object: expected)
            XCTAssertEqual(XCTWaiter.wait(for: [reached], timeout: 12), .completed)
            XCTAssertTrue(app.buttons["open-now-playing"].exists)
            app.terminate()
        }
    }

    @MainActor
    private func seedAlbum(in app: XCUIApplication) -> XCUIElement {
        album(in: app, catalogID: "zophar:/music/nintendo-snes-spc/super-mario-world")
    }

    @MainActor
    private func album(in app: XCUIApplication, catalogID: String) -> XCUIElement {
        let hash = SHA256.hash(data: Data(catalogID.utf8)).map { String(format: "%02x", $0) }.joined()
        return app.buttons["album-\(hash)"]
    }
}
