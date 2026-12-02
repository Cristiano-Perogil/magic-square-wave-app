import Foundation
import PlayerDomain

package enum CatalogRestoration {
    struct Reconciliation {
        var aliases: [String: String] = [:]
        // Incoming ID → installed ID. The installed track retains its original media.
        var retained: [String: String] = [:]
    }

    private struct TrackOrigin: Hashable {
        let name: String
        let index: Int
        let portableSound: Bool

        init?(id: String, filename: String) {
            guard let format = PlayableFormat(rawValue: (filename as NSString).pathExtension.lowercased()),
                  format != .nsfe else { return nil }
            // NSFE logical indices can change when its embedded playlist is reordered.
            name = filename.precomposedStringWithCanonicalMapping.lowercased()
            index = format.containsSubtracks ? Int(id.split(separator: "-").last ?? "") ?? 0 : 0
            portableSound = format.portableSoundVersion != nil
        }
    }

    static func reconcile(
        for missing: Set<String>, expected: Set<String>, knownNames: [String: String], incoming: [Track]
    ) throws -> Reconciliation {
        let incomingIDs = Set(incoming.map(\.id))
        let known = expected.subtracting(incomingIDs).compactMap { id -> (String, TrackOrigin)? in
            guard let name = knownNames[id], let origin = TrackOrigin(id: id, filename: name) else { return nil }
            return (id, origin)
        }
        let byOrigin = Dictionary(grouping: known, by: { $0.1 })
        let incomingOrigins = incoming.compactMap { track -> (String, TrackOrigin)? in
            guard !expected.contains(track.id),
                  let origin = TrackOrigin(id: track.id, filename: track.sourceName) else { return nil }
            return (track.id, origin)
        }
        let incomingByOrigin = Dictionary(grouping: incomingOrigins, by: { $0.1 })
        var result = Reconciliation()
        for (origin, pending) in byOrigin {
            let mustRestore = pending.contains { missing.contains($0.0) }
            let matches = Set(incomingByOrigin[origin, default: []].map { $0.0 })
            guard mustRestore || (origin.portableSound && !matches.isEmpty) else { continue }
            guard pending.count == 1, let id = pending.first?.0,
                  matches.count == 1, let replacement = matches.first else {
                throw ImportError.incompleteRestoration
            }
            if mustRestore {
                result.aliases[id] = replacement
            } else {
                result.retained[replacement] = id
            }
        }
        guard missing.isSubset(of: result.aliases.keys) else { throw ImportError.incompleteRestoration }
        return result
    }

    package static func legacyMissingASTNames(in issues: [String]) -> [String] {
        let suffixes = [" — formato ainda indisponível.", ". Formato ainda indisponível."]
        return issues.compactMap { issue in
            guard let suffix = suffixes.first(where: { issue.hasSuffix($0) }) else { return nil }
            let filename = String(issue.dropLast(suffix.count)).precomposedStringWithCanonicalMapping.lowercased()
            return filename.hasSuffix(".ast") ? filename : nil
        }
    }
}
