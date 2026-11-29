import XCTest

final class PlaybackTests: XCTestCase {
    @MainActor
    func testMiniPlayerStaysVisibleWhilePaused() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let miniPlayer = app.buttons["open-now-playing"]
        XCTAssertFalse(miniPlayer.waitForExistence(timeout: 5))
        let game = app.buttons["game-Super Mario World"]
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
}
