import Foundation
import PlayerDomain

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
