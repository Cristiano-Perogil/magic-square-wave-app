@MainActor
protocol CampaignRecommending {
    var isAvailable: Bool { get }
    func recommend(_ cues: [PlaylistCampaign.Cue], request: String) async throws -> [Int]
}

enum CampaignRecommendationError: Error {
    case contextLimit
}

@MainActor
struct CampaignMatching {
    let recommender: any CampaignRecommending

    func assign(_ cues: [PlaylistCampaign.Cue], request: String) async throws -> [String: PlaylistCampaign.Candidate] {
        var seen = Set<String>()
        let distinct = cues.filter { !$0.candidates.isEmpty && seen.insert($0.key).inserted }
        var matches: [String: PlaylistCampaign.Candidate] = [:]
        // Campaign requests use confirmed metadata matches as the starting point. Custom selections go to the model.
        let words = PlaylistRequest.tokens(request)
        let campaign = [" completa ", " completo ", " cronologia ", " do titulo ", " ate os creditos "]
            .contains { words.contains($0) }
        let custom = [" apenas ", " somente ", " so ", " sem ", " omita ", " pule ", " exclua ", " ignore "]
            .contains { words.contains($0) }
        let unresolved = distinct.filter { cue in
            guard campaign, !custom, let direct = cue.directMatch else { return true }
            matches[cue.key] = direct
            return false
        }
        for offset in stride(from: 0, to: unresolved.count, by: 4) {
            try Task.checkCancellation()
            let chunk = Array(unresolved.dropFirst(offset).prefix(4))
            let selected = try await match(chunk, request: request)
            matches.merge(selected) { original, _ in original }
        }
        return matches
    }

    private func match(_ cues: [PlaylistCampaign.Cue], request: String) async throws -> [String: PlaylistCampaign.Candidate] {
        try Task.checkCancellation()
        let choices: [Int]
        do {
            choices = try await recommender.recommend(cues, request: request)
        } catch CampaignRecommendationError.contextLimit where cues.count > 1 {
            var selected: [String: PlaylistCampaign.Candidate] = [:]
            for cue in cues {
                let match = try await match([cue], request: request)
                selected.merge(match) { original, _ in original }
            }
            return selected
        }
        var matches: [String: PlaylistCampaign.Candidate] = [:]
        for (cue, choice) in zip(cues, choices) {
            if (1...cue.candidates.count).contains(choice) {
                matches[cue.key] = cue.candidates[choice - 1]
            }
        }
        return matches
    }
}
