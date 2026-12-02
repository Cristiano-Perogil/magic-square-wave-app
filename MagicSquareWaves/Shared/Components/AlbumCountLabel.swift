import SwiftUI

struct AlbumCountLabel: View {
    let count: Int

    var body: some View {
        Label(count == 1 ? "1 álbum" : "\(count) álbuns", systemImage: "square.stack")
            .font(AppFont.secondary)
            .foregroundStyle(AppColor.secondaryText)
    }
}
