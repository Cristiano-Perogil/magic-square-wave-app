import SwiftUI

struct TrackRowLabel<Leading: View>: View {
    let title: String
    var subtitle: String?
    var isCurrent: Bool
    @ViewBuilder let leading: () -> Leading

    var body: some View {
        HStack(spacing: 12) {
            leading().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(isCurrent ? AppColor.accent : AppColor.text)
                if let subtitle {
                    Text(subtitle).font(AppFont.secondary).foregroundStyle(AppColor.secondaryText)
                }
            }
            if isCurrent && subtitle != nil {
                Spacer(minLength: 4)
                Image(systemName: "waveform").foregroundStyle(AppColor.accent).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
