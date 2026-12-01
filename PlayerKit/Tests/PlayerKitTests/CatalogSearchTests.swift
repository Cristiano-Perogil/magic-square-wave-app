import Foundation
@testable import PlayerCatalog
import Testing

@Test func catalogSearchNormalizesTitlesIndependentlyOfTheirProvider() {
    let sequel = CatalogSearchQuery(" Duck Tales   ² ")
    #expect(sequel.normalized == "Duck Tales 2")
    #expect(sequel.alternateSpellings(limit: 3) == ["DuckTales 2"])
    #expect(sequel.matches(title: "Disney’s DuckTales 2 (US)"))
    #expect(!sequel.matches(title: "DuckTales 20"))
    #expect(CatalogSearchQuery("Pokémon").matches(title: "Pokemon Stadium"))
    #expect(CatalogSearchQuery("StarFox").alternateSpellings(limit: 3) == ["Star Fox"])
    let lowercaseSpellings = CatalogSearchQuery("starfox").alternateSpellings(limit: 3)
    #expect(lowercaseSpellings.contains("star fox"))
    #expect(lowercaseSpellings.count == 3)
    #expect(CatalogSearchQuery("megaman 2").alternateSpellings(limit: 3).contains("mega man 2"))
    #expect(CatalogSearchQuery("StarFox", maximumLength: 7).alternateSpellings(limit: 3).isEmpty)
    #expect(CatalogSearchQuery("castlevaniajudgment").fragments == ["castl", "gment"])
    #expect(CatalogSearchQuery("donkeykongcountry").fragments == ["donke", "untry"])
}

@Test func zopharSearchMergesMatchesFromAllSpellingsAndKeepsNativeResults() async throws {
    let original = searchGame("duck-tales", title: "Duck Tales")
    let sequel = searchGame("ducktales-2", title: "Disney’s DuckTales 2")
    let alternateTitle = searchGame("regional", title: "Regional Title", alternativeTitle: "DuckTales JP")
    let nativePartial = searchGame("duck-hunt", title: "Duck Hunt")
    let unrelated = searchGame("tale-spin", title: "TaleSpin")
    let page = try await ZopharSource().searchPage(query: CatalogSearchQuery("Duck Tales"), number: 1) { spelling in
        switch spelling {
        case "Duck Tales": [original, nativePartial]
        case "DuckTales": [sequel, original, alternateTitle, unrelated]
        default: []
        }
    }
    #expect(page.games == [original, nativePartial, sequel, alternateTitle])
    #expect(!page.hasNext)
}

@Test func zopharSearchVerifiesFragmentResultsAgainstTheCompleteQuery() async throws {
    let query = CatalogSearchQuery("donkeykongcountry 2")
    let sequel = searchGame("sequel", title: "Donkey Kong Country 2 - Diddy's Kong Quest")
    let original = searchGame("original", title: "Donkey Kong Country")
    let other = searchGame("other", title: "Donkey Kong Jr.")
    let page = try await ZopharSource().searchPage(query: query, number: 1) { spelling in
        query.fragments.contains(spelling) ? [sequel, original, other] : []
    }
    #expect(page.games == [sequel])
}

@Test func zopharSearchPaginatesMergedResultsAndDeduplicatesBeforeSlicing() async throws {
    let source = ZopharSource()
    let requests = SearchRequests()
    let originals = (0..<50).map { searchGame("release-\($0)", title: "Duck Tales 2") }
    let sequel = searchGame("ducktales-2-us", title: "Disney’s DuckTales 2 (US)")
    let unrelated = searchGame("ducktales-20", title: "DuckTales 20")
    let query = CatalogSearchQuery("Duck Tales ²")
    let fetch: @Sendable (String) async throws -> [CatalogGame] = { spelling in
        await requests.record(spelling)
        return spelling == "DuckTales 2" ? [originals[0], sequel, unrelated] : originals
    }

    let first = try await source.searchPage(query: query, number: 1, fetch: fetch)
    let second = try await source.searchPage(query: query, number: 2, fetch: fetch)
    let previous = try await source.searchPage(query: query, number: 1, fetch: fetch)
    #expect(first.games == originals)
    #expect(first.hasNext)
    #expect(second.games == [sequel])
    #expect(second.number == 2)
    #expect(!second.hasNext)
    #expect(previous.games == first.games)
    #expect(await requests.terms.sorted() == ["Duck Tales 2", "DuckTales 2"])
}

@Test func zopharSearchKeepsVerifiedResultsWhenAnAlternativeTimesOut() async throws {
    let source = ZopharSource()
    let wanted = searchGame("super-mario-world", title: "Super Mario World")
    let query = CatalogSearchQuery("Super Mario World")
    let page = try await source.searchPage(query: query, number: 1) { spelling in
        switch spelling {
        case query.normalized: [wanted]
        case "SuperMario World": throw URLError(.timedOut)
        default: []
        }
    }
    #expect(page.games == [wanted])
}

@Test(arguments: [1, 2])
func zopharSearchSurfacesAnAlternativeTimeoutAsARetryableFailure(number: Int) async {
    let query = CatalogSearchQuery("Duck Tales 2")
    await #expect(throws: URLError(.timedOut)) {
        try await ZopharSource().searchPage(query: query, number: number) { spelling in
            if spelling == "DuckTales 2" { throw URLError(.timedOut) }
            return number == 1 ? [] : [searchGame("unrelated", title: "Unrelated")]
        }
    }
}

@Test func zopharSearchReplacesItsSnapshotWhenTheConsoleScopeChanges() async throws {
    let source = ZopharSource()
    let requests = SearchRequests()
    let query = CatalogSearchQuery("Mario")
    let fetch: @Sendable (String) async throws -> [CatalogGame] = { spelling in
        await requests.record(spelling)
        return [searchGame("mario", title: "Mario")]
    }
    _ = try await source.searchPage(query: query, number: 1, enabled: [.nes, .snes], fetch: fetch)
    _ = try await source.searchPage(query: query, number: 1, enabled: [.snes, .nes], fetch: fetch)
    _ = try await source.searchPage(query: query, number: 1, enabled: [.nes], fetch: fetch)
    _ = try await source.searchPage(query: query, number: 1, console: .nes, enabled: [.nes], fetch: fetch)
    _ = try await source.searchPage(query: query, number: 1, enabled: [.nes, .snes], fetch: fetch)
    #expect(await requests.terms == Array(repeating: "Mario", count: 4))
}

@Test func zopharSearchIgnoresAnEarlierResponseWhenUpdatingItsSnapshot() async throws {
    let source = ZopharSource()
    let entered = AsyncStream.makeStream(of: Void.self)
    let release = AsyncStream.makeStream(of: Void.self)
    let earlierQuery = CatalogSearchQuery("Mario")
    let currentQuery = CatalogSearchQuery("Kirby")
    let currentGame = searchGame("kirby", title: "Kirby")
    let earlier = Task {
        try await source.searchPage(query: earlierQuery, number: 1) { _ in
            entered.continuation.yield(())
            for await _ in release.stream { break }
            return [searchGame("mario", title: "Mario")]
        }
    }
    defer { release.continuation.finish() }
    for await _ in entered.stream { break }
    _ = try await source.searchPage(query: currentQuery, number: 1) { _ in [currentGame] }
    release.continuation.finish()
    _ = try await earlier.value

    let cached = try await source.searchPage(query: currentQuery, number: 1) { _ in [] }
    #expect(cached.games == [currentGame])
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["MSW_ZOPHAR_TEST_LIVE"] == "1"))
func zopharLiveSearchFindsTitlesWithVariantWordSpacing() async throws {
    let source = ZopharSource()
    for (console, query, slugs) in [
        (nil, "Duck Tales 2", ["ducktales-2"]),
        (CatalogConsole.nes, "Duck Tales ²", ["ducktales-2"]),
        (CatalogConsole.nes, "Duck Tales", ["duck-tales", "ducktales-2"]),
        (CatalogConsole.snes, "Earth Bound", ["earthbound"]),
        (CatalogConsole.snes, "donkeykongcountry", ["donkey-kong-country"]),
        (CatalogConsole.wii, "castlevaniajudgment", ["castlevania-judgment"]),
        (CatalogConsole.wii, "New Super Mario Bros.", ["new-super-mario-bros-wii"])
    ] {
        let page = try await source.page(console: console, query: query, number: 1, enabled: [.nes, .snes, .wii])
        #expect(Set(slugs).isSubset(of: page.games.map { $0.sourceURL.lastPathComponent }))
    }

    let starFox = try await source.page(console: .snes, query: "starfox", number: 1)
    #expect(Set(["Star Fox", "Star Fox 2"]).isSubset(of: starFox.games.map(\.title)))

    let first = try await source.page(console: nil, query: "super", number: 1, enabled: [.nes, .snes, .wii])
    let second = try await source.page(console: nil, query: "super", number: 2, enabled: [.nes, .snes, .wii])
    #expect(first.hasNext)
    #expect(!second.games.isEmpty)
    #expect(Set(first.games.map(\.id)).isDisjoint(with: second.games.map(\.id)))
}

private actor SearchRequests {
    private(set) var terms: [String] = []

    func record(_ term: String) { terms.append(term) }
}

private func searchGame(_ slug: String, title: String, alternativeTitle: String? = nil) -> CatalogGame {
    CatalogGame(id: slug, title: title, alternativeTitle: alternativeTitle, console: .nes,
                sourceURL: URL(string: "https://www.zophar.net/music/nintendo-nes-nsf/\(slug)")!)
}
