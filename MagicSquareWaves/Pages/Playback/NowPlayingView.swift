import PlayerDomain
import SwiftUI

struct NowPlayingView: View {
    let model: PlayerViewModel
    let track: Track
    @Environment(\.dismiss) private var dismiss
    @AccessibilityFocusState private var focusTitle: Bool

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let sideBySide = geometry.size.width > geometry.size.height
                let layout = sideBySide ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 16))
                layout {
                    artwork
                        .frame(maxWidth: sideBySide ? geometry.size.width * 0.38 : .infinity)
                    controls
                        .frame(maxWidth: 420)
                        .layoutPriority(1)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background {
                LinearGradient(colors: [AppColor.playerStart, AppColor.playerEnd],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
            }
            .navigationTitle("Agora reproduzindo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Fechar", systemImage: "chevron.down") { dismiss() }
                        .accessibilityIdentifier("close-now-playing")
                }
            }
        }
        .task { focusTitle = true }
    }

    private var artwork: some View {
        GeometryReader { geometry in
            let side = min(360, geometry.size.width, geometry.size.height)
            AlbumCover(url: model.currentArtworkURL)
                .frame(width: side, height: side)
                .shadow(color: AppColor.artworkShadow, radius: 16, y: 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                ScrollingTitle(title: track.title)
                    .id(track.id)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focusTitle)
                    .accessibilityIdentifier("now-playing-title")
                Text(model.currentAlbumTitle)
                    .font(AppFont.secondary)
                    .foregroundStyle(AppColor.secondaryText)
                    .lineLimit(1)
            }

            Text(Duration.seconds(model.elapsed).formatted(.time(pattern: .minuteSecond)))
                .font(AppFont.elapsed)
                .foregroundStyle(AppColor.secondaryText)
                .accessibilityLabel("Tempo decorrido")
                .accessibilityIdentifier("playback-elapsed")
                .accessibilityValue(Duration.seconds(model.elapsed).formatted(.units(allowed: [.minutes, .seconds])))

            HStack(spacing: 0) {
                TrackNavigationButton(model: model, direction: .previous, large: true)
                    .frame(maxWidth: .infinity)
                PlaybackButton(model: model, large: true)
                    .frame(maxWidth: .infinity)
                TrackNavigationButton(model: model, direction: .next, large: true)
                    .frame(maxWidth: .infinity)
            }

            HStack {
                Spacer()
                Button {
                    model.setShuffle(!model.shuffleEnabled)
                } label: {
                    Label("Aleatório", systemImage: "shuffle")
                        .font(AppFont.emphasizedSecondary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(model.shuffleEnabled ? AppColor.accent.opacity(0.18) : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(model.shuffleEnabled ? AppColor.accent : AppColor.secondaryText)
                .accessibilityValue(model.shuffleEnabled ? "Ativado" : "Desativado")
                Spacer()
            }
        }
    }
}
