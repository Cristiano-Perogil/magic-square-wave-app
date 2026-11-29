import PlayerDomain
import SwiftUI
import UIKit

struct AlbumCover: View {
    let url: URL?
    var cornerRadius: CGFloat = 19
    @State private var loaded: (url: URL, image: UIImage)?

    var body: some View {
        ConsoleCover()
            .overlay {
                if let loaded, loaded.url == url {
                    Image(uiImage: loaded.image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .task(id: url) {
                loaded = nil
                if let url, let image = UIImage(contentsOfFile: url.path) {
                    loaded = (url, image)
                }
            }
            .accessibilityHidden(true)
    }
}

struct ConsoleCover: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 19)
            .fill(
                LinearGradient(
                    colors: [Color(red: 0.13, green: 0.35, blue: 0.37), Color(red: 0.08, green: 0.15, blue: 0.24)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                GeometryReader { geometry in
                    Image(systemName: "gamecontroller.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(.mint)
                        .frame(width: geometry.size.width * 0.42)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)
    }
}

struct PlaybackButton: View {
    let model: PlayerViewModel
    var large = false

    var body: some View {
        Button {
            Task { await model.togglePlayback() }
        } label: {
            Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: large ? 28 : 17, weight: .semibold))
                .frame(width: large ? 70 : 44, height: large ? 70 : 44)
                .background {
                    if large { Circle().fill(Color.mint) }
                }
                .foregroundStyle(large ? .black : .primary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.isPlaying ? "Pausar" : "Reproduzir")
        .accessibilityIdentifier(large ? "now-playing-transport" : "mini-player-transport")
    }
}

struct TrackNavigationButton: View {
    enum Direction {
        case previous, next
    }

    let model: PlayerViewModel
    let direction: Direction
    var large = false

    var body: some View {
        Button {
            Task {
                switch direction {
                case .previous: await model.previous()
                case .next: await model.next()
                }
            }
        } label: {
            Image(systemName: direction == .previous ? "backward.fill" : "forward.fill")
                .font(.system(size: large ? 25 : 17, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!(direction == .previous ? model.canGoPrevious : model.canGoNext))
        .accessibilityLabel(direction == .previous ? "Faixa anterior" : "Próxima faixa")
    }
}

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
                LinearGradient(colors: [Color(red: 0.08, green: 0.22, blue: 0.25), .black],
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
            AlbumCover(url: model.artworkURL(for: track))
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.28), radius: 16, y: 8)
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
                Text(track.game)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text(Duration.seconds(model.elapsed).formatted(.time(pattern: .minuteSecond)))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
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
                    Task { await model.setShuffle(!model.shuffleEnabled) }
                } label: {
                    Label("Aleatório", systemImage: "shuffle")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(model.shuffleEnabled ? Color.mint.opacity(0.18) : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(model.shuffleEnabled ? .mint : .secondary)
                .accessibilityValue(model.shuffleEnabled ? "Ativado" : "Desativado")
                Spacer()
            }
        }
    }
}

private struct ScrollingTitle: View {
    let title: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var start = Date()
    @ScaledMetric(relativeTo: .title) private var height: CGFloat = 36

    var body: some View {
        GeometryReader { geometry in
            if reduceMotion {
                Text(title)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                let scrolls = textWidth > geometry.size.width
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !scrolls)) { timeline in
                    let gap: CGFloat = 32
                    let distance = textWidth + gap
                    let traveled = CGFloat(max(0, timeline.date.timeIntervalSince(start))) * 35
                    let offset = scrolls ? traveled.truncatingRemainder(dividingBy: distance) : 0
                    HStack(spacing: gap) {
                        Text(title)
                            .fixedSize()
                            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
                                textWidth = width
                                start = Date()
                            }
                        if scrolls {
                            Text(title).fixedSize()
                        }
                    }
                    .offset(x: -offset)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .leading)
                }
            }
        }
        .font(.title.bold())
        .frame(height: height)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}
