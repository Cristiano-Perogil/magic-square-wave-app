import CryptoKit
import XCTest

final class LibraryNavigationTests: XCTestCase {
    @MainActor
    func testConsoleShortcutOpensCountAndAlbumGrid() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let shortcut = app.buttons["shortcut-snes"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 25))
        XCTAssertEqual(shortcut.label, "Super Nintendo")
        shortcut.tap()

        let console = app.navigationBars["Super Nintendo"]
        XCTAssertTrue(console.waitForExistence(timeout: 10))
        let count = app.descendants(matching: .any)["console-album-count"].firstMatch
        XCTAssertTrue(count.exists)
        let number = count.label.split(separator: " ").first.flatMap { Int($0) } ?? 0
        XCTAssertGreaterThan(number, 0)
        XCTAssertEqual(count.label, number == 1 ? "1 álbum" : "\(number) álbuns")

        let album = album(in: app, key: "zophar:/music/nintendo-snes-spc/super-mario-world")
        XCTAssertTrue(album.waitForExistence(timeout: 10))
        album.tap()
        XCTAssertTrue(app.buttons["album-shuffle-transport"].waitForExistence(timeout: 10))

        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(console.waitForExistence(timeout: 10))
        console.buttons["BackButton"].tap()
        XCTAssertTrue(shortcut.waitForExistence(timeout: 10))
    }

    @MainActor
    func testConsoleFiltersInstalledAlbumsAndShowsExactCount() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let snesAlbum = album(in: app, key: "zophar:/music/nintendo-snes-spc/super-mario-world")
        let wiiAlbum = album(in: app, key: "test:/finite-wii")
        XCTAssertTrue(snesAlbum.waitForExistence(timeout: 25))
        try XCTSkipUnless(
            wiiAlbum.waitForExistence(timeout: 5), "Requires the synthetic Wii album on a clean simulator."
        )

        let count = app.descendants(matching: .any)["console-album-count"].firstMatch
        for (id, included, excluded) in [("snes", snesAlbum, wiiAlbum), ("wii", wiiAlbum, snesAlbum)] {
            app.buttons["shortcut-\(id)"].tap()
            XCTAssertTrue(count.wait(for: \.label, toEqual: "1 álbum", timeout: 10))
            XCTAssertTrue(included.exists)
            XCTAssertFalse(excluded.exists)
            app.navigationBars.buttons["BackButton"].firstMatch.tap()
        }
    }

    @MainActor
    private func album(in app: XCUIApplication, key: String) -> XCUIElement {
        let id = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return app.buttons["album-\(id)"]
    }
}
