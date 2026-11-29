import XCTest

final class CatalogNavigationTests: XCTestCase {
    @MainActor
    func testSearchIsVisibleOnCatalogAndConsoleEntry() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let catalog = app.tabBars.buttons["Catálogo"]
        XCTAssertTrue(catalog.waitForExistence(timeout: 15))
        catalog.tap()
        let globalSearch = app.searchFields.matching(NSPredicate(format: "placeholderValue == %@", "Buscar jogos")).firstMatch
        XCTAssertTrue(globalSearch.waitForExistence(timeout: 10))
        XCTAssertTrue(globalSearch.isHittable)

        for (id, title) in [("nes", "NES / Famicom"), ("wii", "Nintendo Wii")] {
            let console = app.buttons["catalog-console-\(id)"]
            XCTAssertTrue(console.isHittable)
            console.tap()
            let consoleSearch = app.searchFields
                .matching(NSPredicate(format: "placeholderValue == %@", "Buscar em \(title)")).firstMatch
            XCTAssertTrue(consoleSearch.waitForExistence(timeout: 10))
            XCTAssertTrue(consoleSearch.isHittable)
            if id == "wii" {
                let firstGame = app.buttons
                    .matching(NSPredicate(format: "identifier BEGINSWITH %@", "catalog-game-")).firstMatch
                assertDetailOpensAndReturns(in: app, from: firstGame)
                searchForMario(in: app, field: consoleSearch)
                let closeSearch = app.navigationBars[title].buttons["Fechar"]
                if closeSearch.exists { closeSearch.tap() }
            }
            app.navigationBars[title].buttons["BackButton"].tap()
            XCTAssertTrue(globalSearch.waitForExistence(timeout: 10))
            XCTAssertTrue(globalSearch.isHittable)
        }
    }

    @MainActor
    func testGameOpensFromGlobalSearch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let catalog = app.tabBars.buttons["Catálogo"]
        XCTAssertTrue(catalog.waitForExistence(timeout: 15))
        catalog.tap()
        let search = app.searchFields.matching(NSPredicate(format: "placeholderValue == %@", "Buscar jogos")).firstMatch
        searchForMario(in: app, field: search, switchTabs: true)
    }

    @MainActor
    func testImportIssuesOpenInASubpage() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let catalog = app.tabBars.buttons["Catálogo"]
        XCTAssertTrue(catalog.waitForExistence(timeout: 15))
        catalog.tap()

        let search = app.searchFields.matching(NSPredicate(format: "placeholderValue == %@", "Buscar jogos")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("Super Mario Galaxy")
        let game = app.buttons["catalog-game-zophar:/music/nintendo-wii/super-mario-galaxy"]
        XCTAssertTrue(game.waitForExistence(timeout: 25))
        guard game.label.contains("Na biblioteca") else { throw XCTSkip("A amostra instalada de Galaxy é necessária.") }
        game.tap()

        let warnings = app.buttons["catalog-import-issues"]
        XCTAssertTrue(warnings.waitForExistence(timeout: 10))
        let issue = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Faixa inválida.ast")).firstMatch
        XCTAssertFalse(issue.exists)
        warnings.tap()
        XCTAssertTrue(app.navigationBars["Avisos de importação"].waitForExistence(timeout: 10))
        XCTAssertTrue(issue.exists)

        app.tabBars.buttons["Biblioteca"].tap()
        catalog.tap()
        XCTAssertTrue(issue.exists)
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(warnings.exists)
    }

    @MainActor
    private func searchForMario(in app: XCUIApplication, field: XCUIElement, switchTabs: Bool = false) {
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("New Super Mario Bros.")
        let game = app.buttons["catalog-game-zophar:/music/nintendo-wii/new-super-mario-bros-wii"]
        assertDetailOpensAndReturns(in: app, from: game, verifyDownload: true, switchTabs: switchTabs)
    }

    @MainActor
    private func assertDetailOpensAndReturns(
        in app: XCUIApplication, from game: XCUIElement, verifyDownload: Bool = false, switchTabs: Bool = false
    ) {
        XCTAssertTrue(game.waitForExistence(timeout: 25))
        game.tap()
        let subtitle = app.staticTexts["catalog-album-subtitle"]
        XCTAssertTrue(subtitle.waitForExistence(timeout: 10))
        if verifyDownload {
            let download = app.buttons["catalog-add-to-library"]
            XCTAssertTrue(download.waitForExistence(timeout: 15))
            XCTAssertEqual(download.label, "Baixar")
            XCTAssertTrue(download.isHittable)
            XCTAssertGreaterThanOrEqual(download.frame.height.rounded(), 44)
            XCTAssertGreaterThanOrEqual(download.frame.minY + 0.001, subtitle.frame.maxY)
            XCTAssertFalse(app.buttons["catalog-close-album"].exists)
            if switchTabs {
                app.tabBars.buttons["Biblioteca"].tap()
                app.tabBars.buttons["Configurações"].tap()
                app.tabBars.buttons["Catálogo"].tap()
                XCTAssertTrue(subtitle.exists)
                XCTAssertTrue(download.isHittable)
                XCTAssertFalse(app.progressIndicators["Carregando álbum"].exists)
            }
        }
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(game.waitForExistence(timeout: 15))
        XCTAssertFalse(subtitle.exists)
    }
}
