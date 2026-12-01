import Foundation
import PlayerDomain

package enum CatalogRestoration {
    private struct TrackOrigin: Hashable {
        let name: String
        let index: Int

        init?(id: String, filename: String) {
            guard let format = PlayableFormat(rawValue: (filename as NSString).pathExtension.lowercased()),
                  format != .nsfe else { return nil }
            // NSFE logical indices can change when its embedded playlist is reordered.
            name = filename.precomposedStringWithCanonicalMapping.lowercased()
            index = format.containsSubtracks ? Int(id.split(separator: "-").last ?? "") ?? 0 : 0
        }
    }

    static func replacements(
        for missing: Set<String>, expected: Set<String>, knownNames: [String: String], incoming: [Track]
    ) throws -> [String: String] {
        guard !missing.isEmpty else { return [:] }
        let known = expected.compactMap { id -> (String, TrackOrigin)? in
            guard let name = knownNames[id], let origin = TrackOrigin(id: id, filename: name) else { return nil }
            return (id, origin)
        }
        let byOrigin = Dictionary(grouping: known, by: { $0.1 })
        let originsByID = Dictionary(uniqueKeysWithValues: known)
        let incomingOrigins = incoming.compactMap { track -> (String, TrackOrigin)? in
            guard let origin = TrackOrigin(id: track.id, filename: track.sourceName) else { return nil }
            return (track.id, origin)
        }
        let incomingByOrigin = Dictionary(grouping: incomingOrigins, by: { $0.1 })
        var replacements: [String: String] = [:]
        var used: Set<String> = []
        for id in missing {
            guard let origin = originsByID[id], byOrigin[origin]?.count == 1,
                  let matches = incomingByOrigin[origin], matches.count == 1, let replacement = matches.first?.0,
                  !expected.contains(replacement), used.insert(replacement).inserted else {
                throw ImportError.incompleteRestoration
            }
            replacements[id] = replacement
        }
        return replacements
    }

    package static func legacyMissingASTNames(in issues: [String]) -> [String] {
        let suffix = " — formato ainda indisponível."
        return issues.compactMap { issue in
            guard issue.hasSuffix(suffix) else { return nil }
            let filename = String(issue.dropLast(suffix.count)).precomposedStringWithCanonicalMapping.lowercased()
            return filename.hasSuffix(".ast") ? filename : nil
        }
    }
}
