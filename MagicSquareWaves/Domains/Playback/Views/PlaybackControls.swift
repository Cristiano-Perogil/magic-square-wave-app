import SwiftUI

struct PlaybackButton: View {
    let model: PlayerViewModel
    var large = false

    var body: some View {
        Button {
            Task { await model.togglePlayback() }
        } label: {
            Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                .font(AppFont.playbackIcon(large: large))
                .frame(width: large ? 70 : 44, height: large ? 70 : 44)
                .background {
                    if large { Circle().fill(AppColor.accent) }
                }
                .foregroundStyle(large ? AppColor.onAccent : AppColor.text)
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
    @State private var activationCount = 0

    var body: some View {
        Button {
            activationCount += 1
            Task {
                switch direction {
                case .previous: await model.previous()
                case .next: await model.next()
                }
            }
        } label: {
            Image(systemName: direction == .previous ? "backward.fill" : "forward.fill")
                .symbolEffect(.bounce, value: activationCount)
                .font(AppFont.navigationIcon(large: large))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!(direction == .previous ? model.canGoPrevious : model.canGoNext))
        .accessibilityLabel(direction == .previous ? "Faixa anterior" : "Próxima faixa")
    }
}
