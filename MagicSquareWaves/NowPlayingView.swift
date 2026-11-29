import PlayerDomain
import SwiftUI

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
        .disabled(model.isChangingPlayback)
        .accessibilityLabel(model.isPlaying ? "Pausar" : "Reproduzir")
        .accessibilityIdentifier(large ? "now-playing-transport" : "mini-player-transport")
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
                VStack(alignment: .center, spacing: 10) {
                    ConsoleCover()
                        .aspectRatio(1, contentMode: .fit)
                        .frame(width: max(80, min(320, geometry.size.width - 48, geometry.size.height * 0.40)))
                    ScrollingTitle(title: track.title)
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($focusTitle)
                    Text(track.game)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                    Text(Duration.seconds(model.elapsed).formatted(.time(pattern: .minuteSecond)))
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Tempo decorrido")
                        .accessibilityIdentifier("playback-elapsed")
                        .accessibilityValue(Duration.seconds(model.elapsed).formatted(.units(allowed: [.minutes, .seconds])))
                    Text("Reprodução contínua")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 20) {
                        Button { Task { await model.previous() } } label: {
                            Image(systemName: "backward.end.fill").frame(width: 44, height: 44)
                        }
                        .disabled(!model.canGoPrevious || model.isChangingPlayback)
                        .accessibilityLabel("Faixa anterior")
                        PlaybackButton(model: model, large: true)
                        Button { Task { await model.next() } } label: {
                            Image(systemName: "forward.end.fill").frame(width: 44, height: 44)
                        }
                        .disabled(!model.canGoNext || model.isChangingPlayback)
                        .accessibilityLabel("Próxima faixa")
                    }
                    Button {
                        Task { await model.setShuffle(!model.shuffleEnabled) }
                    } label: {
                        Label("Aleatório", systemImage: "shuffle")
                            .foregroundStyle(model.shuffleEnabled ? .mint : .secondary)
                    }
                    .accessibilityValue(model.shuffleEnabled ? "Ativado" : "Desativado")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 20)
            }
            .navigationTitle("Agora reproduzindo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("close-now-playing")
                }
            }
        }
        .task { focusTitle = true }
    }
}


private struct ScrollingTitle: View {
    let title: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .largeTitle) private var height: CGFloat = 48

    var body: some View {
        GeometryReader { geometry in
            let overflow = max(0, textWidth - geometry.size.width)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || overflow == 0)) { timeline in
                let gap: CGFloat = 48
                let distance = textWidth + gap
                let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: max(1, Double(distance / 35)))
                let offset = reduceMotion || overflow == 0 ? 0 : CGFloat(phase) * 35
                HStack(spacing: gap) {
                    Text(title)
                        .lineLimit(1)
                        .fixedSize()
                        .background {
                            GeometryReader { textGeometry in
                                Color.clear.onAppear { textWidth = textGeometry.size.width }
                                    .onChange(of: textGeometry.size.width) { _, width in textWidth = width }
                            }
                        }
                    if overflow > 0 && !reduceMotion {
                        Text(title).lineLimit(1).fixedSize().accessibilityHidden(true)
                    }
                }
                .offset(x: -offset)
                .frame(width: geometry.size.width, alignment: overflow > 0 ? .leading : .center)
            }
            .clipped()
        }
        .frame(height: height)
        .accessibilityLabel(title)
    }
}
