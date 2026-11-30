import PlayerDomain
import SwiftUI

struct MiniPlayer: View {
    let model: PlayerViewModel
    let track: Track
    let focus: AccessibilityFocusState<Bool>.Binding
    let openPlayer: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 5) {
            Button {
                openPlayer()
            } label: {
                HStack(spacing: 10) {
                    AlbumCover(url: model.currentArtworkURL, cornerRadius: 6)
                        .frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title)
                            .font(AppFont.emphasizedSecondary)
                            .foregroundStyle(AppColor.accent)
                        if !typeSize.isAccessibilitySize {
                            Text(model.currentAlbumTitle).font(AppFont.caption).foregroundStyle(AppColor.secondaryText)
                        }
                    }
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Agora reproduzindo, \(track.title), \(model.currentAlbumTitle)")
            .accessibilityIdentifier("open-now-playing")
            .accessibilityFocused(focus)

            PlaybackButton(model: model)
            TrackNavigationButton(model: model, direction: .next)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }
}
