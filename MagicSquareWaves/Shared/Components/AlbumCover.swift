import SwiftUI

struct AlbumCover: View {
    let url: URL?
    var cornerRadius: CGFloat = 19
    @State private var loaded: (url: URL, image: UIImage)?

    var body: some View {
        ConsoleCover(cornerRadius: 0)
            .overlay {
                if let loaded, loaded.url == url {
                    Image(uiImage: loaded.image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .task(id: url) {
                loaded = nil
                if let url, let image = UIImage(contentsOfFile: url.path) {
                    loaded = (url, image)
                }
            }
            .accessibilityHidden(true)
    }
}
