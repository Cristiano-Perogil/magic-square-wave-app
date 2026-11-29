import PlayerCatalog
import SwiftUI

enum CatalogRoute: Hashable {
    case console(CatalogConsole)
    case game(CatalogGame)
    case importIssues
}

struct CatalogView: View {
    let catalog: CatalogClient
    @State private var path: [CatalogRoute] = []
    @State private var album: CatalogAlbumModel?

    var body: some View {
        NavigationStack(path: navigationPath) {
            CatalogBrowseView(catalog: catalog, console: nil) { console in
                guard path.isEmpty else { return }
                path.append(.console(console))
            }
            .navigationDestination(for: CatalogRoute.self) { route in
                switch route {
                case let .console(console):
                    CatalogBrowseView(catalog: catalog, console: console)
                case let .game(game):
                    if let album, album.game.id == game.id {
                        CatalogAlbumView(sourceName: catalog.sourceName, model: album)
                    }
                case .importIssues:
                    if let album {
                        CatalogImportIssuesView(issues: album.downloadState.issues)
                    }
                }
            }
        }
    }

    private var navigationPath: Binding<[CatalogRoute]> {
        Binding(get: { path }, set: { routes in
            let game = routes.reversed().compactMap { route -> CatalogGame? in
                if case let .game(game) = route { return game }
                return nil
            }.first
            if album?.game.id != game?.id {
                album?.cancelLoading()
                album = game.map { CatalogAlbumModel(catalog: catalog, game: $0) }
            }
            path = routes
        })
    }
}

private struct CatalogBrowseView: View {
    let catalog: CatalogClient
    let selectConsole: (CatalogConsole) -> Void
    @State private var model: CatalogBrowseModel
    private var console: CatalogConsole? { model.console }

    init(catalog: CatalogClient, console: CatalogConsole?, selectConsole: @escaping (CatalogConsole) -> Void = { _ in }) {
        self.catalog = catalog
        self.selectConsole = selectConsole
        _model = State(initialValue: CatalogBrowseModel(catalog: catalog, console: console))
    }

    var body: some View {
        @Bindable var model = model
        let request = model.request
        List {
            if console == nil {
                Link("Faixas e metadados do \(catalog.sourceName)", destination: catalog.sourceURL)
                    .font(.subheadline)
                    .listRowSeparator(.hidden)
            }
            switch model.state {
            case .consoles:
                consoleGrid
            case let .loading(isSearch):
                ProgressView(isSearch ? "Buscando jogos" : "Carregando jogos")
            case let .results(page):
                CatalogPageContent(catalog: catalog, page: page, previous: model.previousPage, next: model.nextPage)
            case let .failure(message, canRetry):
                Text(message).foregroundStyle(.secondary)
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
                            .font(.largeTitle)
                            .foregroundStyle(.mint)
                            .accessibilityHidden(true)
                        Text(console.name).font(.headline).multilineTextAlignment(.center)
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

private struct CatalogPageContent: View {
    let catalog: CatalogClient
    let page: CatalogPage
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
                    Text(game.title).font(.headline)
                    if let alternative = game.alternativeTitle { Text(alternative).font(.subheadline) }
                    Text(([game.console.name, game.console.format] + [game.year, game.developer].compactMap { $0 }).joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if case .available = catalog.state(for: game) {
                        Label("Na biblioteca", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.mint)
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

struct CatalogTransferStatus: View {
    let state: CatalogDownloadState

    var body: some View {
        switch state {
        case .ready:
            EmptyView()
        case let .downloading(bytes, expected):
            if let expected {
                let percent = Int(Double(min(bytes, expected)) / Double(expected) * 100)
                ProgressView(value: Double(min(bytes, expected)), total: Double(expected)) {
                    Text("Baixando · \(percent)%")
                } currentValueLabel: {
                    Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                }
            } else {
                ProgressView("Baixando · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))")
            }
        case .importing:
            ProgressView("Validando e importando faixas")
        case let .available(issues):
            Label(issues.isEmpty ? "Disponível offline" : "Disponível offline com avisos", systemImage: "checkmark.circle")
                .foregroundStyle(.mint)
        case let .interrupted(message, _, _):
            Label(message, systemImage: "exclamationmark.circle")
                .foregroundStyle(.secondary)
        }
    }
}
