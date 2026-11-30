import Foundation
import PlayerDomain

struct PlaybackQueueItem: Identifiable, Equatable {
    let track: Track
    let albumID: String
    var entry: PlaylistEntry?
    var id: UUID? { entry?.id }
}
