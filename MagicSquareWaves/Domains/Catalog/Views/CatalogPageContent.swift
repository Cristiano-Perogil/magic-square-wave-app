import PlayerCatalog
import SwiftUI

struct CatalogPageContent: View {
    let page: CatalogPage
    let isInLibrary: (String) -> Bool
    let previous: () -> Void
    let next: () -> Void

    var body: some View {
        if page.hasNext || page.number > 1 {
            HStack {
                Button("Anterior", action: previous).disabled(page.number == 1)
                Spacer()
                Text("Página \(page.number)")
                Spacer()
                Button("Próxima", action: next).disabled(!page.hasNext)
            }
            .buttonStyle(.borderless)
        }
        if page.games.isEmpty { Text("Nenhum jogo encontrado.") }
        ForEach(page.games) { game in
            NavigationLink(value: CatalogRoute.game(game)) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(game.title).font(AppFont.headline)
                    if let alternative = game.alternativeTitle { Text(alternative).font(AppFont.secondary) }
                    Text(([game.console.name, game.console.format] + [game.year, game.developer].compactMap { $0 }).joined(separator: " · "))
                        .font(AppFont.secondary)
                        .foregroundStyle(AppColor.secondaryText)
                    if isInLibrary(game.libraryKey) {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle")
                                .accessibilityHidden(true)
                            Text("Na biblioteca")
                        }
                        .font(AppFont.caption)
                        .foregroundStyle(AppColor.accent)
                        .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .accessibilityElement(children: .combine)
            .contentShape(.accessibility, Rectangle())
            .accessibilityIdentifier("catalog-game-\(game.id)")
        }
    }
}
