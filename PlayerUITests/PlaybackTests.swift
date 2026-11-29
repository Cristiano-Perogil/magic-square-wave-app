import XCTest

final class PlaybackTests: XCTestCase {
    @MainActor
    func testDefaultTrackPlaysPausesAndResumes() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let miniPlay = app.buttons["mini-player-transport"]
        XCTAssertTrue(miniPlay.waitForExistence(timeout: 25))
        XCTAssertTrue(app.staticTexts["Super Mario World"].firstMatch.exists)
        XCTAssertEqual(miniPlay.label, "Reproduzir")
        miniPlay.tap()
        XCTAssertTrue(miniPlay.wait(for: \.label, toEqual: "Pausar", timeout: 12))

        let nowPlaying = app.buttons["open-now-playing"]
        nowPlaying.tap()
        let fullPlay = app.buttons["now-playing-transport"]
        XCTAssertTrue(fullPlay.waitForExistence(timeout: 10))
        let elapsed = app.staticTexts["playback-elapsed"]
        XCTAssertTrue(elapsed.waitForExistence(timeout: 8))

        fullPlay.tap()
        XCTAssertTrue(fullPlay.wait(for: \.label, toEqual: "Reproduzir", timeout: 8))
        let pausedPosition = try XCTUnwrap(elapsed.value as? String)
        fullPlay.tap()
        XCTAssertTrue(fullPlay.wait(for: \.label, toEqual: "Pausar", timeout: 8))
        let advanced = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in (elapsed.value as? String) != pausedPosition },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [advanced], timeout: 8), .completed)
        fullPlay.tap()
        XCTAssertTrue(fullPlay.wait(for: \.label, toEqual: "Reproduzir", timeout: 8))
        app.buttons["close-now-playing"].tap()
        XCTAssertTrue(nowPlaying.waitForExistence(timeout: 8))
    }
}
