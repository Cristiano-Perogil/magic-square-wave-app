import Foundation
import PlayerCatalog
import PlayerDomain

@MainActor
struct PlaylistGenerator {
    enum Progress: String {
        case research = "Buscando fontes de gameplay…"
        case analyze = "Analisando as faixas…"
        case compile = "Compilando cronologia…"
    }

    let catalogAlbum: @MainActor @Sendable (LibraryGame) async -> CatalogAlbum?
    let relationships: (String) async throws -> [String: String]
    let research: any GameplayResearching
    let recommender: any CampaignRecommending

    var isAvailable: Bool { recommender.isAvailable }

    func generate(
        _ request: PlaylistRequest, continuation: PortalContinuation,
        update: (Progress) -> Void
    ) async throws -> PlaylistReview {
        guard isAvailable else { throw PlaylistGenerationError.unavailable }
        guard request.isReady else { throw PlaylistGenerationError.localGames }
        update(.research)
        var found: [(LibraryGame, [GameplayPage], CatalogAlbum?)] = []
        for game in request.games {
            async let pages = research.pages(for: game.metadata?.title ?? game.name, platform: game.platform)
            async let album = catalogAlbum(game)
            found.append((game, try await pages, await album))
            try Task.checkCancellation()
        }

        update(.analyze)
        let graphs = try found.map { game, pages, album in
            try PlaylistCampaign(game: game, pages: pages, catalog: album)
        }
        let route = try Self.route(graphs: graphs, request: request, continuation: continuation)
        try Task.checkCancellation()
        update(.compile)
        let cues = route.flatMap(\.cues)
        var choices = try await CampaignMatching(recommender: recommender).assign(cues, request: request.text)
        var saved: [String: [String: String]] = [:]
        for game in request.games { saved[game.id] = try await relationships(game.id) }
        var seen = Set<String>()
        var uncertain: [PlaylistCampaign.Cue] = []
        for cue in cues where seen.insert(cue.key).inserted {
            if let id = saved[cue.albumID]?[cue.key],
               let track = request.games.first(where: { $0.id == cue.albumID })?.tracks.first(where: { $0.id == id }) {
                let candidate = PlaylistCampaign.Candidate(track: track, names: track.title, reference: "")
                choices[cue.key] = candidate
            } else if cue.directMatch == nil || choices[cue.key] == nil {
                uncertain.append(cue)
            }
        }
        guard !choices.isEmpty || !uncertain.isEmpty else { throw PlaylistGenerationError.empty }
        var sources = Set<URL>()
        let orderedSources = graphs.flatMap(\.sources).filter { sources.insert($0).inserted }
        var warnings = ["Confira a ordem e as associações sugeridas com base nas fontes encontradas."]
        if !uncertain.isEmpty { warnings.append("\(uncertain.count) associações precisam de revisão.") }
        return PlaylistReview(title: graphs.map(\.title).joined(separator: " → "), sources: orderedSources,
                              warnings: warnings, cues: cues, choices: choices, uncertain: uncertain)
    }

    private static func route(
        graphs: [PlaylistCampaign], request: PlaylistRequest, continuation: PortalContinuation
    ) throws -> [PlaylistCampaign.Node] {
        guard request.hasPortal else { return graphs.flatMap { $0.route() } }
        guard graphs.count == 2, let phase = request.coordinates.first else { throw PlaylistGenerationError.invalidRoute }
        let first = graphs[0].route()
        guard let exit = first.firstIndex(where: { $0.id == phase }) else { throw PlaylistGenerationError.phase(phase) }
        let target = request.coordinates.dropFirst().first ?? "title"
        let middle = graphs[1].route(from: target)
        guard !middle.isEmpty else { throw PlaylistGenerationError.phase(target) }
        let prefix = Array(first.prefix(through: exit))
        let suffix = continuation == .resume ? Array(first.dropFirst(exit + 1)) : []
        return prefix + middle + suffix
    }
}
