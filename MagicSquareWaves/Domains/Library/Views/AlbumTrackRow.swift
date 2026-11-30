import PlayerDomain
import SwiftUI

struct AlbumTrackRow: View {
    let track: Track
    let number: Int
    let albumID: String
    let model: PlayerViewModel
    let playbackStatus: LocalizedStringKey
    let remove: (LibraryViewModel.Removal) -> Void
    @ScaledMetric(relativeTo: .subheadline) private var trackNumberWidth: CGFloat = 32

    var body: some View {
        let isCurrent = model.playingAlbumID == albumID && model.playerTrack?.id == track.id
        let numberWidth = trackNumberWidth
        return Button {
            Task { await model.play(track, in: albumID) }
        } label: {
            TrackRowLabel(title: track.title, isCurrent: isCurrent) {
                Group {
                    if isCurrent {
                        Image(systemName: "waveform")
                            .foregroundStyle(AppColor.accent)
                    } else {
                        Text(number, format: .number)
                            .monospacedDigit()
                            .foregroundStyle(AppColor.secondaryText)
                    }
                }
                .font(AppFont.secondary)
                .frame(width: numberWidth, alignment: .trailing)
            }
        }
        .swipeActions {
            Button("Remover", systemImage: "trash", role: .destructive) {
                remove(.init(albumID: albumID, trackID: track.id))
            }
        }
        .accessibilityLabel("Faixa \(number), \(track.title)")
        .accessibilityValue(isCurrent ? playbackStatus : "")
        .accessibilityIdentifier("track-\(track.sourceName)")
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + numberWidth + 12 }
    }
}
