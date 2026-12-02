import SwiftUI

struct PlaylistCover: View {
    let data: Data?

    var cornerRadius: CGFloat = 12

    var body: some View {
        AppColor.accent.opacity(0.13)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let data, let image = UIImage(data: data) {
                    GeometryReader { proxy in
                        Image(uiImage: image)
                            .resizable().scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                } else {
                    Image(systemName: "music.note.list").font(AppFont.largeIcon).foregroundStyle(AppColor.accent)
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .accessibilityHidden(true)
    }
}
