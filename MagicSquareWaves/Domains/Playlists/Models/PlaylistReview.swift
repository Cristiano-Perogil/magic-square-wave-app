import Foundation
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
