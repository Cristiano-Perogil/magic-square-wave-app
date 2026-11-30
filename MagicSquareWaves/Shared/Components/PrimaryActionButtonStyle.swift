import SwiftUI

struct PrimaryActionButtonStyle: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.action)
            .foregroundStyle(AppColor.onAccent)
            .padding(.horizontal, compact ? 12 : 16)
            .frame(minWidth: compact ? 74 : nil, minHeight: compact ? 32 : 44)
            .background(AppColor.accent, in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
    }
}
