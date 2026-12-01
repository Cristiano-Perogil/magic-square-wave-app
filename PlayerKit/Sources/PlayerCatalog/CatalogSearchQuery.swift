import Foundation

/// Normalizes title searches without depending on a provider or its search API.
public struct CatalogSearchQuery: Sendable {
    public let normalized: String
    private let key: String
    private let maximumLength: Int

    public init(_ text: String, maximumLength: Int = .max) {
        self.maximumLength = max(0, maximumLength)
        normalized = text.precomposedStringWithCompatibilityMapping.prefix(self.maximumLength)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        key = Self.words(in: normalized).joined()
    }

    public func alternateSpellings(limit: Int) -> [String] {
        guard limit > 0 else { return [] }
        let separated = normalized.replacingOccurrences(
            of: #"(?<=\p{Ll})(?=\p{Lu})"#, with: " ", options: .regularExpression
        )
        var candidates = [separated]
        let terms = normalized.split(separator: " ").map(String.init)
        let letterTerms = terms.indices.filter { terms[$0].allSatisfy(\.isLetter) }
        for index in letterTerms where letterTerms.contains(index + 1) {
            var joined = terms
            let suffix = joined.remove(at: index + 1)
            joined[index] += suffix
            candidates.append(joined.joined(separator: " "))
        }
        if separated == normalized, letterTerms.count == 1, let index = letterTerms.first {
            candidates.append(contentsOf: Self.splits(of: terms, at: index, limit: limit))
        }

        var seen: Set<String> = [normalized.lowercased()]
        return Array(candidates.filter {
            $0.count <= maximumLength && seen.insert($0.lowercased()).inserted
        }.prefix(limit))
    }

    /// Candidate retrieval for providers that support partial terms. Validate titles with `matches(title:)`.
    public var fragments: [String] {
        guard let word = Self.words(in: normalized).filter({ $0.allSatisfy(\.isLetter) })
            .max(by: { $0.count < $1.count }), word.count >= 6 else { return [] }
        let length = word.count >= 10 ? 5 : 3
        let prefix = String(word.prefix(length))
        let suffix = String(word.suffix(length))
        return prefix == suffix ? [prefix] : [prefix, suffix]
    }

    public func matches(title: String) -> Bool {
        guard !key.isEmpty else { return false }
        let words = Self.words(in: title)
        for start in words.indices {
            var phrase = ""
            for word in words[start...] {
                phrase += word
                if phrase == key { return true }
                if !key.hasPrefix(phrase) { break }
            }
        }
        return false
    }

    private static func splits(of terms: [String], at index: Int, limit: Int) -> [String] {
        let letters = Array(terms[index])
        guard letters.count >= 6 else { return [] }
        // Prioritize splits with two substantial terms and bound speculative searches.
        let boundaries = (2...(letters.count - 2)).sorted {
            let left = abs($0 * 2 - letters.count)
            let right = abs($1 * 2 - letters.count)
            return left == right ? $0 < $1 : left < right
        }
        return boundaries.prefix(limit).map { boundary in
            var separated = terms
            separated[index] = String(letters[..<boundary]) + " " + String(letters[boundary...])
            return separated.joined(separator: " ")
        }
    }

    private static func words(in text: String) -> [Substring] {
        text.precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }
    }
}
