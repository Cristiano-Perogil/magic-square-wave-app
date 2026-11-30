import SwiftUI

struct RemovalMenuButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Label {
                Text(title)
            } icon: {
                if let icon = UIImage(systemName: "trash") {
                    Image(uiImage: icon.withTintColor(AppColor.destructiveIcon, renderingMode: .alwaysOriginal))
                        .renderingMode(.original)
                }
            }
        }
    }
}
