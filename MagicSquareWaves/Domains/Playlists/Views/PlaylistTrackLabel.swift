import SwiftUI

struct PlaylistTrackLabel: View {
    let item: PlaybackQueueItem
    let player: PlayerViewModel
    var isCurrent = false

    var body: some View {
        TrackRowLabel(title: item.track.title, subtitle: item.track.game, isCurrent: isCurrent) {
            AlbumCover(url: player.artwork.artworkURL(forAlbumID: item.albumID), cornerRadius: 6)
                .frame(width: 44, height: 44)
        }
    }
}
