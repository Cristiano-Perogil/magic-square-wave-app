import CryptoKit
import XCTest

final class CatalogNavigationTests: XCTestCase {
    @MainActor
    func testInstalledAlbumOpensInLibraryAndPreservesCatalogNavigation() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let catalogKey = "zophar:/music/nintendo-snes-spc/super-mario-world"
        let albumID = SHA256.hash(data: Data(catalogKey.utf8)).map { String(format: "%02x", $0) }.joined()
        let library = app.tabBars.buttons["Biblioteca"]
        let catalog = app.tabBars.buttons["Catálogo"]
        XCTAssertTrue(library.waitForExistence(timeout: 15))
        let album = app.buttons["album-\(albumID)"]
        try XCTSkipUnless(album.waitForExistence(timeout: 10), "Requires the installed reference album.")
        catalog.tap()
        let search = app.searchFields.matching(NSPredicate(format: "placeholderValue == %@", "Buscar jogos")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("Super Mario World")
        let game = app.buttons["catalog-game-\(catalogKey)"]
        XCTAssertTrue(game.waitForExistence(timeout: 25))
        XCTAssertTrue(game.label.contains("Na biblioteca"))
        game.tap()
        let open = app.buttons["catalog-open-library-album"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        XCTAssertTrue(open.isHittable)
        open.tap()
        XCTAssertTrue(app.buttons["album-shuffle-transport"].waitForExistence(timeout: 10))
        XCTAssertTrue(library.isSelected)
        catalog.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 10))

        library.tap()
        removeReferenceTrack(in: app)
        catalog.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        let restore = app.buttons["catalog-download-available-tracks"]
        assertRestorationPrompt(in: app, open: open, restore: restore)
        app.navigationBars["Detalhes do jogo"].buttons["BackButton"].tap()
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        XCTAssertTrue(game.label.contains("Na biblioteca"))
    }

    @MainActor
    private func assertRestorationPrompt(in app: XCUIApplication, open: XCUIElement, restore: XCUIElement) {
        XCTAssertTrue(restore.waitForExistence(timeout: 15))
        XCTAssertTrue(restore.isEnabled)
        XCTAssertEqual(restore.label, "A pendências sobre este jogo")
        XCTAssertEqual(restore.frame.height, open.frame.height, accuracy: 1)
        XCTAssertGreaterThanOrEqual(restore.frame.width.rounded(), 44)
        XCTAssertGreaterThanOrEqual(restore.frame.minX, open.frame.maxX)
        XCTAssertLessThanOrEqual(restore.frame.minX - open.frame.maxX, 16)
        restore.tap()
        let prompt = app.alerts["Restaurar faixas?"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertTrue(prompt.buttons["Restaurar"].exists)
        prompt.buttons["Cancelar"].tap()
        XCTAssertTrue(restore.isHittable)
    }

    @MainActor
    private func removeReferenceTrack(in app: XCUIApplication) {
        let track = app.buttons["track-03 Yoshi's Island.spc"]
        if !track.isHittable { app.swipeUp() }
        XCTAssertTrue(track.isHittable)
        track.swipeLeft()
        app.buttons["Remover"].tap()
        let alert = app.alerts["Remover da biblioteca?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Remover"].tap()
        XCTAssertTrue(track.waitForNonExistence(timeout: 10))
    }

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
        XCTAssertTrue(app.navigationBars["Detalhes do jogo"].exists)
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
