import Observation
import PlayerDomain

@MainActor @Observable
final class PlaylistSuggestionsModel {
    private(set) var review: PlaylistReview
    private let suggestions: [String: PlaylistCampaign.Candidate]
    private let games: [LibraryGame]
    private let save: (String, String, String) async throws -> Void
    var error: String?
    var isSaving = false

    init(review: PlaylistReview, games: [LibraryGame],
         save: @escaping (String, String, String) async throws -> Void) {
        self.review = review
        self.games = games
        self.save = save
        suggestions = review.choices
        for cue in review.uncertain { self.review.choices.removeValue(forKey: cue.key) }
    }

    func suggestion(for cue: PlaylistCampaign.Cue) -> PlaylistCampaign.Candidate? { suggestions[cue.key] }

    func tracks(for cue: PlaylistCampaign.Cue) -> [Track] {
        let proposed = cue.candidates.map(\.track)
        let all = games.first { $0.id == cue.albumID }?.tracks ?? []
        return proposed + all.filter { !proposed.contains($0) }
    }

    func accept(_ track: Track, for cue: PlaylistCampaign.Cue) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            try await save(cue.albumID, cue.key, track.id)
            review.choices[cue.key] = .init(track: track, names: track.title, reference: "")
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func completedReview() -> PlaylistReview {
        var result = review
        let missing = result.uncertain.filter { result.choices[$0.key] == nil }.count
        result.warnings = ["Confira a ordem e as associações sugeridas com base nas fontes encontradas."]
        if missing > 0 { result.warnings.append("\(missing) associações ficaram sem confirmação.") }
        return result
    }
}
