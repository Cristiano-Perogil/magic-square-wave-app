import Foundation
import FoundationModels
import PlayerCatalog
import PlayerDomain

struct PlaylistReview {
    let title: String
    let sources: [URL]
    var warnings: [String]
    let cues: [PlaylistCampaign.Cue]
    var choices: [String: PlaylistCampaign.Candidate]
    let uncertain: [PlaylistCampaign.Cue]

    var entries: [PlaylistEntry] {
        cues.compactMap { cue in
            guard let candidate = choices[cue.key] else { return nil }
            return PlaylistEntry(albumID: cue.albumID, trackID: candidate.track.id, duration: cue.duration)
        }
    }
}

enum PlaylistGenerationError: LocalizedError {
    case unavailable, localGames, evidence(String), phase(String), empty, invalidRoute

    var errorDescription: String? {
        switch self {
        case .unavailable: "O modelo local está indisponível neste dispositivo."
        case .localGames: "Use o nome dos jogos como aparece na biblioteca. A geração precisa dos álbuns instalados."
        case let .evidence(game): "As fontes consultadas ainda não permitiram estruturar a cronologia de \(game)."
        case let .phase(id): "A fase \(id) não foi confirmada nas fontes de gameplay encontradas."
        case .empty: "Nenhuma faixa da biblioteca pôde ser associada à cronologia."
        case .invalidRoute: "Indique a fase inicial do portal e os dois jogos na ordem desejada."
        }
    }
}

enum PortalContinuation: String, CaseIterable, Identifiable {
    case resume = "Voltar ao primeiro jogo"
    case stay = "Terminar no destino"
    var id: Self { self }
}

struct PlaylistRequest {
    let text: String
    let games: [LibraryGame]
    let hasPortal: Bool
    let coordinates: [String]
    let continuation: PortalContinuation?
    let ambiguous: Bool

    @MainActor init(text: String, installed: [LibraryGame]) {
        self.text = text
        let prompt = Self.tokens(text)
        let matches: [(LibraryGame, String.Index, Int)] = installed.compactMap { game in
            let names = [game.name, game.metadata?.title, game.metadata?.alternativeTitle, game.tracks.first?.game]
                .compactMap { $0 }.filter { $0 != "Sem jogo identificado" }
            let ranges = names.compactMap { name -> (String.Index, Int)? in
                guard let range = Self.match(name, in: prompt) else { return nil }
                return (range.lowerBound, name.count)
            }
            guard let match = ranges.min(by: { $0.0 == $1.0 ? $0.1 > $1.1 : $0.0 < $1.0 }) else { return nil }
            return (game, match.0, match.1)
        }.sorted { lhs, rhs in
            lhs.1 == rhs.1 ? lhs.2 > rhs.2 : lhs.1 < rhs.1
        }
        var ambiguous = false
        let grouped = Dictionary(grouping: matches) { $0.1 }
        games = grouped.keys.sorted().compactMap { position in
            guard let candidates = grouped[position], let first = candidates.first else { return nil }
            let tied = candidates.filter { $0.2 == first.2 }
            guard tied.count > 1 else { return first.0 }
            let byPlatform = tied.filter { prompt.contains(Self.tokens($0.0.platform)) }
            if byPlatform.count == 1 { return byPlatform[0].0 }
            ambiguous = true
            return nil
        }
        self.ambiguous = ambiguous
        hasPortal = prompt.contains(" portal ")
        let normalized = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        let phase = #/(?i:([1-9][0-9]?)[oº°]?\s+mundo,?\s+fase\s+([1-9][0-9]?)|\bfase\s+([1-9][0-9]?)\s*[-–]\s*([1-9][0-9]?))\b/#
        let ordinals = ["primeiro": "1", "segundo": "2", "terceiro": "3", "quarto": "4", "quinto": "5",
                        "sexto": "6", "setimo": "7", "oitavo": "8", "nono": "9"]
        let readable = normalized.split(separator: " ").map { word in ordinals[String(word)] ?? String(word) }
            .joined(separator: " ")
        coordinates = readable.matches(of: phase).compactMap {
            guard let world = $0.1 ?? $0.3, let area = $0.2 ?? $0.4 else { return nil }
            return "\(world)-\(area)"
        }
        if normalized.contains("sem voltar") || normalized.contains("nao volte") || normalized.contains("so de ida") {
            continuation = .stay
        } else if normalized.contains("volte") || normalized.contains("retome") || normalized.contains("retorne") {
            continuation = .resume
        } else {
            continuation = nil
        }
    }

    var isReady: Bool {
        !ambiguous && !games.isEmpty && (!hasPortal || games.count == 2 && !coordinates.isEmpty)
    }

    static func tokens(_ value: String) -> String {
        let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        let words = folded.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        return " " + words + " "
    }

    private static func match(_ name: String, in prompt: String) -> Range<String.Index>? {
        let normalized = tokens(name).trimmingCharacters(in: .whitespaces)
        guard !normalized.isEmpty else { return nil }
        let literal = NSRegularExpression.escapedPattern(for: normalized)
        if let match = prompt.range(of: "(?<!\\S)" + literal + "(?!\\S)", options: .regularExpression) {
            return match
        }
        let compact = normalized.filter { !$0.isWhitespace }
        guard (6...120).contains(compact.count) else { return nil }
        let pattern = compact.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s*")
        return prompt.range(of: "(?<!\\S)" + pattern + "(?!\\S)", options: .regularExpression)
    }
}

@MainActor
struct PlaylistGenerator {
    enum Progress: String {
        case research = "Buscando fontes de gameplay…"
        case analyze = "Analisando as faixas…"
        case compile = "Compilando cronologia…"
    }

    private let catalog: CatalogClient
    private let relationships: (String) async throws -> [String: String]
    private let research = GameplayResearch()

    init(catalog: CatalogClient, relationships: @escaping (String) async throws -> [String: String]) {
        self.catalog = catalog
        self.relationships = relationships
    }

    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    func generate(
        _ request: PlaylistRequest, continuation: PortalContinuation,
        update: (Progress) -> Void
    ) async throws -> PlaylistReview {
        guard Self.isAvailable else { throw PlaylistGenerationError.unavailable }
        guard request.isReady else { throw PlaylistGenerationError.localGames }
        update(.research)
        var found: [(LibraryGame, [GameplayPage], CatalogAlbum?)] = []
        for game in request.games {
            async let pages = research.pages(for: game.metadata?.title ?? game.name, platform: game.platform)
            async let album = catalogAlbum(for: game)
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
        var choices = try await CampaignMatching().assign(cues, request: request.text)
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

    private func catalogAlbum(for game: LibraryGame) async -> CatalogAlbum? {
        let title = game.metadata?.title ?? game.name
        guard let page = try? await catalog.search(query: title, number: 1) else { return nil }
        let name = PlaylistRequest.tokens(title)
        let platform = game.tracks.first?.format.platformKey
        let matches = page.games.filter {
            PlaylistRequest.tokens($0.title) == name && ($0.console.id == platform)
        }
        guard matches.count == 1, let item = matches.first else { return nil }
        return try? await catalog.album(for: item)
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
