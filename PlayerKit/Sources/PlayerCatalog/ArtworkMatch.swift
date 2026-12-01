import Foundation

public struct ArtworkMatch: Sendable {
    private enum Platform: Sendable {
        case nes, snes, wii, playstation, nintendoDS, other
    }

    private static let platformNames: [String: Platform] = [
        "nes": .nes, "nes / famicom": .nes, "famicom": .nes, "nintendo nes": .nes,
        "nintendo entertainment system": .nes,
        "wii": .wii, "nintendo wii": .wii, "wii u": .other, "nintendo wii u": .other,
        "playstation": .playstation, "sony playstation": .playstation, "ps1": .playstation, "psx": .playstation,
        "playstation 2": .other, "ps2": .other, "nintendo ds": .nintendoDS, "nds": .nintendoDS,
        "nintendo 3ds": .other, "3ds": .other,
        "snes": .snes, "super nes": .snes, "super nintendo": .snes, "super famicom": .snes,
        "super nintendo entertainment system": .snes,
        "game boy": .other, "game boy color": .other, "game boy advance": .other,
        "gb": .other, "gbc": .other, "gba": .other, "arcade": .other,
        "mega drive": .other, "genesis": .other, "nintendo switch": .other
    ]

    private static let platformSuffix: NSRegularExpression = {
        let names = platformNames.keys.sorted { $0.count > $1.count }
            .map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        do {
            return try NSRegularExpression(pattern: #"(?i)(?:\s*[\[(]\s*("# + names
                + #")\s*[\])]|(?:\s+|\s*[-–—:]\s*)("# + names + #"))\s*$"#)
        } catch {
            preconditionFailure("Invalid platform pattern: \(error)")
        }
    }()

    public let queries: [String]
    private let titles: Set<String>
    private let titlesWithoutPossessive: Set<String>
    private let platform: Platform?
    private let year: Int?

    public init(title: String, alternativeTitle: String?, platform: String, releaseDate: String?) {
        let variants = [title, alternativeTitle].compactMap { $0 }.map(Self.parse)
        var seen: Set<String> = []
        queries = variants.map(\.title).filter { !$0.isEmpty && seen.insert(Self.titleKey($0)).inserted }
        titles = Set(queries.map(Self.titleKey))
        titlesWithoutPossessive = Set(queries.compactMap(Self.withoutPossessive).map(Self.titleKey))
        self.platform = Self.platformNames[platform.lowercased()] ?? variants.first?.platform
        if let releaseDate, let range = releaseDate.range(of: #"\b(?:19|20)\d{2}\b"#, options: .regularExpression) {
            year = Int(releaseDate[range])
        } else {
            year = nil
        }
    }

    public func automaticCandidate(in games: [ArtworkGame]) -> ArtworkGame? {
        let candidates = games.compactMap { game in evidence(for: game).map { (game, $0) } }
        guard let best = candidates.map(\.1).max() else { return nil }
        let matches = candidates.filter { $0.1 == best }
        return matches.count == 1 ? matches.first?.0 : nil
    }

    public func rankedSuggestions(in games: [ArtworkGame]) -> [ArtworkGame] {
        let scored: [(index: Int, game: ArtworkGame, score: Int)] = games.enumerated().map { index, game in
            (index, game, evidence(for: game) ?? -1)
        }
        let sorted = scored.sorted { lhs, rhs in
            if lhs.score == rhs.score { return lhs.index < rhs.index }
            return lhs.score > rhs.score
        }
        return sorted.map(\.game)
    }

    private func evidence(for game: ArtworkGame) -> Int? {
        let candidate = Self.parse(game.name)
        let key = Self.titleKey(candidate.title)
        let exactTitle = titles.contains(key)
        var evidence = 0
        if let platform, let candidatePlatform = candidate.platform {
            guard platform == candidatePlatform else { return nil }
            evidence += 4
        }
        if let year, let candidateYear = game.year {
            guard abs(year - candidateYear) <= 1 else { return nil }
            if year == candidateYear { evidence += 2 }
        }
        if exactTitle { return evidence + 1 }
        guard evidence > 0 else { return nil }

        // A possessive prefix may be a brand or part of the title. Require corroborating metadata.
        if let shorterTitle = Self.withoutPossessive(candidate.title) {
            return titles.contains(Self.titleKey(shorterTitle)) ? evidence : nil
        }
        return titlesWithoutPossessive.contains(key) ? evidence : nil
    }

    private static func parse(_ name: String) -> (title: String, platform: Platform?) {
        var title = name.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        var platform: Platform?
        if let suffix = platformSuffix.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
           let range = Range(suffix.range, in: title) {
            let qualifier = Range(suffix.range(at: 1), in: title) ?? Range(suffix.range(at: 2), in: title)
            if let qualifier { platform = platformNames[title[qualifier].lowercased()] }
            title.removeSubrange(range)
        }
        if let article = title.range(of: #"(?i),\s*(the|an|a)\s*$"#, options: .regularExpression) {
            let prefix = title[article].dropFirst().trimmingCharacters(in: .whitespaces)
            title = prefix + " " + title[..<article.lowerBound]
        }
        return (title.trimmingCharacters(in: .whitespacesAndNewlines), platform)
    }

    private static func titleKey(_ title: String) -> String {
        let cleaned = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: #"^(?:the|an|a)\s+"#, with: "", options: .regularExpression)
        return cleaned.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func withoutPossessive(_ title: String) -> String? {
        guard let prefix = title.range(of: #"(?i)^[\p{L}\p{N}][\p{L}\p{N}.-]*['’]s\s+"#, options: .regularExpression)
        else { return nil }
        return String(title[prefix.upperBound...])
    }
}
