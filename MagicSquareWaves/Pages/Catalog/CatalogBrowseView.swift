import PlayerCatalog
import SwiftUI

struct CatalogBrowseView: View {
    let catalog: CatalogClient
    let isInLibrary: (String) -> Bool
    let selectConsole: (CatalogConsole) -> Void
    @State private var model: CatalogBrowseModel
    private var console: CatalogConsole? { model.console }

    init(
        catalog: CatalogClient, console: CatalogConsole?, isInLibrary: @escaping (String) -> Bool,
        selectConsole: @escaping (CatalogConsole) -> Void = { _ in }
    ) {
        self.catalog = catalog
        self.isInLibrary = isInLibrary
        self.selectConsole = selectConsole
        _model = State(initialValue: CatalogBrowseModel(catalog: catalog, console: console))
    }

    var body: some View {
        @Bindable var model = model
        let request = model.request
        List {
            if console == nil {
                Link("Faixas e metadados do \(catalog.sourceName)", destination: catalog.sourceURL)
                    .font(AppFont.secondary)
                    .listRowSeparator(.hidden)
            }
            switch model.state {
            case .consoles:
                consoleGrid
            case let .loading(isSearch):
                LoadingIndicator(isSearch ? "Buscando jogos" : "Carregando jogos")
            case let .results(page):
                CatalogPageContent(page: page, isInLibrary: isInLibrary,
                                   previous: model.previousPage, next: model.nextPage)
            case let .failure(message, canRetry):
                Text(message).foregroundStyle(AppColor.secondaryText)
                if canRetry { Button("Tentar novamente", action: model.retryLoading) }
            }
            if console == nil, let game = catalog.transferGame {
                NavigationLink(value: CatalogRoute.game(game)) {
                    VStack(alignment: .leading) {
                        Text(game.title)
                        CatalogTransferStatus(state: catalog.state(for: game))
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(console?.name ?? "Catálogo")
        .searchable(
            text: $model.search,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: console.map { "Buscar em \($0.name)" } ?? "Buscar jogos"
        )
        .task(id: request) { await model.load(request) }
    }

    private var consoleGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145))], spacing: 14) {
            ForEach(catalog.consoles) { console in
                Button {
                    selectConsole(console)
                } label: {
                    VStack(spacing: 12) {
                        Image(systemName: console.icon)
                            .font(AppFont.largeIcon)
                            .foregroundStyle(AppColor.accent)
                            .accessibilityHidden(true)
                        Text(console.name).font(AppFont.headline).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: 130)
                    .background(.thinMaterial, in: .rect(cornerRadius: 16))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("catalog-console-\(console.id)")
            }
        }
        .listRowSeparator(.hidden)
    }
}
