import Foundation
import MediaDecoder

/// A small in-memory history local to the audio actor.
struct PlaybackHeadroomHistory {
    private enum Scope: Hashable {
        case album(String)
        case track(URL, Int)
    }

    private let capacity: Int
    private var states: [Scope: PlaybackPeakHeadroom] = [:]
    private var recency: [Scope] = []

    init(capacity: Int = 64) {
        self.capacity = max(1, capacity)
    }

    mutating func headroom(albumID: String?, file: URL, trackIndex: Int) -> PlaybackPeakHeadroom {
        let scope = albumID.map(Scope.album) ?? .track(file, trackIndex)
        if let index = recency.firstIndex(of: scope) { recency.remove(at: index) }
        recency.append(scope)
        if let existing = states[scope] { return existing }

        if recency.count > capacity { states.removeValue(forKey: recency.removeFirst()) }
        let headroom = PlaybackPeakHeadroom()
        states[scope] = headroom
        return headroom
    }
}
