import SwiftUI

struct PrimaryActionButtonStyle: ButtonStyle {
    var compact = false
    var circular = false
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .subheadline) private var compactHeight = 32.0

    func makeBody(configuration: Configuration) -> some View {
        let height = compact ? compactHeight : 44
        let horizontalPadding: CGFloat = compact ? 12 : 16
        let shape = circular ? AnyShape(Circle()) : AnyShape(Capsule())
        return configuration.label
            .font(AppFont.action)
            .foregroundStyle(AppColor.onAccent)
            .padding(.horizontal, circular ? 0 : horizontalPadding)
            .frame(minWidth: compact && !circular ? 74 : nil, minHeight: height)
            .frame(width: circular ? height : nil, height: circular ? height : nil)
            .background(AppColor.accent, in: shape)
            .frame(minWidth: circular ? 44 : nil, minHeight: 44)
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
    }
}
