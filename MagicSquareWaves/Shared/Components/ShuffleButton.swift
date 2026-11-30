import SwiftUI

struct ShuffleButton: View {
    let isActive: Bool
    let isPlaying: Bool
    let didFinish: Bool
    let isAvailable: Bool
    let action: () -> Void

    private var label: LocalizedStringKey {
        if !isActive { return "Reproduzir aleatoriamente" }
        if isPlaying { return "Pausar reprodução aleatória" }
        return didFinish ? "Reiniciar reprodução aleatória" : "Retomar reprodução aleatória"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: isActive && isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: 20)
                Image(systemName: "shuffle")
            }
            .font(AppFont.control)
            .foregroundStyle(AppColor.onAccent)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
        }
        .buttonStyle(.glassProminent)
        .tint(AppColor.accent)
        .disabled(!isAvailable)
        .accessibilityLabel(label)
    }
}
