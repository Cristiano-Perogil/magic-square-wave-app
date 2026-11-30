import XCTest

final class SettingsTests: XCTestCase {
    @MainActor
    func testLoopSwitchPersistsAndArtworkHasItsOwnPage() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        openSettings(in: app)

        let toggle = app.switches["playback-loop-setting"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        guard let initialValue = toggle.value as? String else {
            XCTFail("Expected a native switch value")
            return
        }
        let advance = app.switches["playback-advance-setting"]
        let initialAdvance = advance.value as? String
        let changedAdvance = initialAdvance == "1" ? "0" : "1"
        tapSwitch(advance, expecting: changedAdvance)
        let changedValue = initialValue == "1" ? "0" : "1"
        tapSwitch(toggle, expecting: changedValue)

        app.terminate()
        app.launch()
        openSettings(in: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, changedValue)
        XCTAssertEqual(advance.value as? String, changedAdvance)
        tapSwitch(advance, expecting: initialAdvance ?? "0")
        tapSwitch(toggle, expecting: initialValue)

        let provider = app.buttons["artwork-settings-link"]
        XCTAssertTrue(provider.isHittable)
        XCTAssertFalse(app.secureTextFields["Chave da API"].exists)
        provider.tap()
        let title = app.navigationBars["Capas do SteamGridDB"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(app.secureTextFields["Chave da API"].exists || app.buttons["Cancelar integração"].exists)
        title.buttons["BackButton"].tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
    }

    @MainActor
    private func tapSwitch(_ toggle: XCUIElement, expecting value: String) {
        // SwiftUI exposes the whole Form row as a switch. The touch control is on the trailing side.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -26, dy: 0)).tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
    }

    @MainActor
    private func openSettings(in app: XCUIApplication) {
        let tab = app.tabBars.buttons["Configurações"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
    }
}
