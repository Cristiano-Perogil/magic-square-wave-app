import SwiftUI

struct ShortcutItem: Identifiable {
    let id: String
    let label: String
    let icon: String
    let action: () -> Void
}

struct ShortcutBar: View {
    let items: [ShortcutItem]

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(items) { item in
                    Button(action: item.action) {
                        VStack(spacing: 8) {
                            Image(systemName: item.icon)
                                .font(AppFont.sectionIcon)
                                .foregroundStyle(AppColor.accent)
                                .frame(width: 64, height: 64)
                                .background(AppColor.shortcutBackground, in: RoundedRectangle(cornerRadius: AppShape.panelRadius))
                            Text(item.label)
                                .font(AppFont.secondary)
                                .foregroundStyle(AppColor.text)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(width: 88, alignment: .top)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.label)
                    .accessibilityIdentifier("shortcut-\(item.id)")
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}
