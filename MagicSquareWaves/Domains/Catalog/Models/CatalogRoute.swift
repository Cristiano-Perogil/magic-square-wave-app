import PlayerCatalog

enum CatalogRoute: Hashable {
    case console(CatalogConsole)
    case game(CatalogGame)
    case importIssues
}
