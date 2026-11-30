import SwiftUI

struct CollectionHeader<Cover: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let cover: () -> Cover

    var body: some View {
        VStack(spacing: 12) {
            cover().aspectRatio(1, contentMode: .fit).frame(maxWidth: 240)
            Text(title).font(AppFont.collectionTitle).accessibilityAddTraits(.isHeader)
            Text(subtitle).foregroundStyle(AppColor.secondaryText)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}
