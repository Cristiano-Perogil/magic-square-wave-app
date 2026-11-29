import Foundation

public struct CampaignStage: Identifiable, Sendable {
    public let id: String
    public let world: Int
    public let area: Int?
    public let boss: Int?
    public let label: String
    public let source: URL
}

public struct CampaignEvidence: Sendable {
    public let stages: [CampaignStage]

    public init(pages: [GameplayPage]) {
        let recording = pages.first { page in
            guard page.url.host == "speeddemosarchive.com" else { return false }
            let stages = page.observations.compactMap { Self.stage($0, source: page.url) }
            return stages.filter { $0.area != nil }.count >= 4 && stages.contains { $0.boss != nil }
        }
        let routeSources = recording.map { [$0] } ?? pages
        var all: [String: CampaignStage] = [:]
        var order: [String] = []
        for page in routeSources {
            for observation in page.observations {
                guard let stage = Self.stage(observation, source: page.url) else { continue }
                if all[stage.id] == nil {
                    order.append(stage.id)
                    all[stage.id] = stage
                } else if all[stage.id]?.label == stage.id {
                    all[stage.id] = stage
                }
            }
        }
        let detailedWorlds = Set(all.values.filter { $0.area != nil }.map(\.world))
        let postgame = Self.postgameWorlds(pages)
        stages = order.compactMap { all[$0] }.filter {
            !postgame.contains($0.world) && ($0.area != nil || $0.boss != nil || !detailedWorlds.contains($0.world))
        }
    }

    private static func stage(_ text: String, source: URL) -> CampaignStage? {
        let timestamp = #/^\d{1,2}:\d{2}(?::\d{2})?\s*[-–—]\s*/#
        let line = text.replacing(timestamp, with: "")
        let coordinate = #/^(?:(?i:area|stage|level|world|phase|fase|mundo)\s+)?([1-9][0-9]?)[-–.]([1-9][0-9]?)(?![\d.])/#
        if let match = line.firstMatch(of: coordinate), let world = Int(match.1), let area = Int(match.2) {
            let id = "\(world)-\(area)"
            let label = stageLabel(line[match.range.upperBound...], fallback: id)
            return CampaignStage(id: id, world: world, area: area, boss: nil, label: label, source: source)
        }
        let boss = #/^(?:(?i:stage|world|mundo)\s+)?([1-9][0-9]?)[-– ](?i:boss|chefe)\s?([1-9])?/#
        if let match = line.firstMatch(of: boss), let world = Int(match.1) {
            let phase = match.2.flatMap { Int($0) } ?? 1
            let id = "\(world)-boss-\(phase)"
            let label = stageLabel(line[match.range.upperBound...], fallback: "Chefe do mundo \(world)")
            return CampaignStage(id: id, world: world, area: nil, boss: phase, label: label, source: source)
        }
        let chapter = #/^(?i:chapter|mission|world|stage|level|act|round|area|mundo|capítulo|fase)\s+([1-9][0-9]?)(?![\d/.\-])/#
        guard let match = line.firstMatch(of: chapter), let world = Int(match.1) else { return nil }
        let id = String(world)
        let label = stageLabel(line[match.range.upperBound...], fallback: id)
        return CampaignStage(id: id, world: world, area: nil, boss: nil, label: label, source: source)
    }

    private static func postgameWorlds(_ pages: [GameplayPage]) -> Set<Int> {
        let afterCredits = #/(?i:(?:world|mundo)\s+([1-9][0-9]?)\b.{0,125}\b(?:unlocked after beating|unlocked after completing|unlocked after defeating|post.game|pos.jogo|pós.jogo))/#
        return Set(pages.flatMap(\.observations).compactMap { observation in
            observation.firstMatch(of: afterCredits).flatMap { Int($0.1) }
        })
    }

    private static func stageLabel(_ remainder: Substring, fallback: String) -> String {
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":–—-"))
        let label = String(remainder.prefix(90)).trimmingCharacters(in: trim)
        return label.isEmpty ? fallback : label
    }
}
