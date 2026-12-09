import PlayerDomain
import SwiftUI

struct NowPlayingView: View {
    let model: PlayerViewModel
    let track: Track
    let openTrack: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focusTitle: Bool
    @State private var animationElapsed: Duration = .zero
    @State private var animationStartedAt: ContinuousClock.Instant?

    var body: some View {
        GeometryReader { geometry in
            let sideBySide = geometry.size.width > geometry.size.height
            VStack(spacing: 0) {
                Button { dismiss() } label: {
                    Capsule()
                        .fill(AppColor.secondaryText.opacity(0.65))
                        .frame(width: 60, height: 5)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fechar player")
                .accessibilityIdentifier("close-now-playing")

                let layout = sideBySide ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(NowPlayingPortraitLayout())
                layout {
                    artwork
                        .frame(width: sideBySide ? geometry.size.width * 0.38 : nil)
                    controls(sideBySide: sideBySide)
                        .frame(maxWidth: 420)
                        .layoutPriority(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .padding(.horizontal, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            shuffleButton
                .frame(maxWidth: .infinity)
                .padding(.bottom, 8)
        }
        .background {
            LinearGradient(colors: [AppColor.playerStart, AppColor.playerEnd],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
        }
        .task { focusTitle = true }
        .onChange(of: model.isPlaying, initial: true) { _, isPlaying in
            let now = ContinuousClock.now
            if isPlaying {
                animationStartedAt = now
            } else if let startedAt = animationStartedAt {
                animationElapsed += startedAt.duration(to: now)
                animationStartedAt = nil
            }
        }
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

    private func controls(sideBySide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                ScrollingTitle(title: track.title)
                    .id(track.id)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focusTitle)
                    .accessibilityIdentifier("now-playing-title")
                if let albumID = model.playingAlbumID {
                    Button {
                        openTrack(albumID, track.id)
                    } label: {
                        Text(model.currentAlbumTitle)
                            .font(AppFont.secondary)
                            .foregroundStyle(AppColor.accent)
                            .lineLimit(1)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                            .padding(.vertical, -12)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Abrir álbum na biblioteca")
                    .accessibilityIdentifier("now-playing-album")
                } else {
                    Text(model.currentAlbumTitle)
                        .font(AppFont.secondary)
                        .foregroundStyle(AppColor.secondaryText)
                        .lineLimit(1)
                }
            }

            if !sideBySide {
                Spacer(minLength: 0)
            }

            playbackProgress

            HStack(spacing: 0) {
                TrackNavigationButton(model: model, direction: .previous, large: true)
                    .frame(maxWidth: .infinity)
                PlaybackButton(model: model, large: true)
                    .frame(maxWidth: .infinity)
                TrackNavigationButton(model: model, direction: .next, large: true)
                    .frame(maxWidth: .infinity)
            }

            if !sideBySide {
                Spacer(minLength: 0)
            }
        }
    }

    private var playbackProgress: some View {
        VStack(spacing: 6) {
            TimelineView(.animation(paused: !model.isPlaying || reduceMotion)) { _ in
                let runningTime = animationStartedAt?.duration(to: .now) ?? .zero
                let elapsed = (animationElapsed + runningTime) / .seconds(1)
                let phase = elapsed.truncatingRemainder(dividingBy: 3) / 3
                let position = (1 - cos(phase * 2 * .pi)) / 2
                GeometryReader { geometry in
                    let width = geometry.size.width
                    let segment = width * 0.4
                    Capsule().fill(AppColor.secondaryText.opacity(0.25))
                    Capsule().fill(
                        LinearGradient(
                            colors: [.clear, AppColor.accent, .clear],
                            startPoint: .leading, endPoint: .trailing
                        )
                    )
                        .frame(width: segment)
                        .offset(x: (width - segment) * (reduceMotion ? 0.5 : position))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .clipped()
                }
                .frame(height: 6)
                .clipShape(Capsule())
            }
            .accessibilityElement()
            .accessibilityLabel("Indicador de reprodução contínua")
            .accessibilityValue(playbackStatus)
            .accessibilityIdentifier("playback-indicator")
            HStack {
                Text("00:00")
                    .accessibilityHidden(true)
                Spacer()
                Text(Duration.seconds(model.elapsed).formatted(.time(pattern: .minuteSecond)))
                    .accessibilityLabel("Tempo decorrido")
                    .accessibilityIdentifier("playback-elapsed")
                    .accessibilityValue(
                        Duration.seconds(model.elapsed).formatted(.units(allowed: [.minutes, .seconds]))
                    )
            }
            .font(AppFont.elapsed)
            .foregroundStyle(AppColor.secondaryText)
        }
    }

    private var playbackStatus: String {
        if model.didFinishPlayback { return "Concluída" }
        return model.isPlaying ? "Reproduzindo" : "Pausado"
    }

    private var shuffleButton: some View {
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
    }
}

private struct NowPlayingPortraitLayout: Layout {
    private let spacing: CGFloat = 16
    private let maximumArtworkSize: CGFloat = 360

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? maximumArtworkSize
        let controlsHeight = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        let idealHeight = min(width, maximumArtworkSize) + spacing + controlsHeight
        return CGSize(width: width, height: proposal.height ?? idealHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let controls = subviews[1]
        let controlsHeight = controls.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
        let artworkSize = max(0, min(maximumArtworkSize, bounds.width, bounds.height - controlsHeight - spacing))
        let controlsOffset = artworkSize > 0 ? artworkSize + spacing : 0
        let availableControlsHeight = max(controlsHeight, bounds.height - controlsOffset)
        subviews[0].place(at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top,
                          proposal: ProposedViewSize(width: artworkSize, height: artworkSize))
        controls.place(at: CGPoint(x: bounds.midX, y: bounds.minY + controlsOffset), anchor: .top,
                       proposal: ProposedViewSize(width: bounds.width, height: availableControlsHeight))
    }
}
