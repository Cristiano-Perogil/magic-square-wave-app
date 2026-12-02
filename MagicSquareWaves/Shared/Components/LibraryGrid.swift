import SwiftUI

enum CollectionCardStyle {
    static let coverRadius: CGFloat = 19
}

struct LibraryGrid<Header: View, Cards: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let header: () -> Header
    @ViewBuilder let cards: () -> Cards

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header()
                LazyVGrid(
                    columns: [GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 142),
                                       spacing: 16, alignment: .topLeading)],
                    alignment: .leading,
                    spacing: 24,
                    content: cards
                )
            }.padding(16)
        }
    }
}

extension LibraryGrid where Header == EmptyView {
    init(@ViewBuilder cards: @escaping () -> Cards) {
        self.header = { EmptyView() }
        self.cards = cards
    }
}

struct LibraryGridCard<Cover: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let cover: () -> Cover

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            cover().aspectRatio(1, contentMode: .fit)
            ZStack(alignment: .topLeading) {
                labels(reservingSpace: true).hidden().accessibilityHidden(true)
                labels(reservingSpace: false)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private func labels(reservingSpace: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(AppFont.headline).lineLimit(2, reservesSpace: reservingSpace)
            Text(subtitle).font(AppFont.secondary).foregroundStyle(AppColor.secondaryText).lineLimit(2, reservesSpace: reservingSpace)
        }
    }
}
