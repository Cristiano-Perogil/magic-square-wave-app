import PlayerCatalog
import SwiftUI

struct ArtworkSuggestionRow: View {
    let game: ArtworkGame
    let model: LibraryArtworkModel
    let select: (URL?) -> Void
    @State private var preview: ArtworkPreview?

    var body: some View {
        Button {
            select(preview?.reference)
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let preview, let image = UIImage(data: preview.jpeg) {
                        Image(uiImage: image).resizable().scaledToFit()
                    } else {
                        ConsoleCover()
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 8))
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(game.name).foregroundStyle(AppColor.text)
                    if let year = game.year {
                        Text(String(year)).font(AppFont.caption).foregroundStyle(AppColor.secondaryText)
                    }
                }
            }
        }
        .task(id: game.id) {
            preview = await model.artworkPreview(for: game)
        }
    }
}
