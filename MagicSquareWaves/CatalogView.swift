import PlayerCatalog
import SwiftUI

struct CatalogView: View {
    let catalog: CatalogClient
    @State private var search = ""
    @State private var number = 1
    @State private var page: CatalogPage?
    @State private var error: String?
    @State private var retry = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Link("Faixas e metadados do \(catalog.sourceName)", destination: catalog.sourceURL)
                        .font(.subheadline)
                    if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145))], spacing: 14) {
                            ForEach(catalog.consoles) { console in
                                NavigationLink(value: console) {
                                    VStack(spacing: 12) {
                                        Image(systemName: console.icon).font(.largeTitle).foregroundStyle(.mint)
                                        Text(console.name).font(.headline).multilineTextAlignment(.center)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 130)
                                    .background(.thinMaterial, in: .rect(cornerRadius: 16))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else {
                        results
                    }
                    if let game = catalog.transferGame {
                        NavigationLink(value: game) {
                            VStack(alignment: .leading) {
                                Text(game.title)
                                CatalogTransferStatus(state: catalog.state(for: game))
                            }
                        }
                    }
                }.padding()
            }
            .searchable(text: $search, prompt: "Buscar jogos")
            .navigationTitle("Catálogo")
            .navigationDestination(for: CatalogConsole.self) { console in
                ConsoleGamesView(catalog: catalog, console: console)
            }
            .navigationDestination(for: CatalogGame.self) { game in
                CatalogAlbumView(catalog: catalog, game: game)
            }
            .onChange(of: search) { _, _ in number = 1 }
            .task(id: "\(search)-\(number)-\(retry)") {
                let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !query.isEmpty else { page = nil; return }
                page = nil
                error = nil
                do {
                    try await Task.sleep(for: .milliseconds(300))
                    let result = try await catalog.search(query: query, number: number)
                    guard !Task.isCancelled else { return }
                    page = result
                } catch {
                    if !Task.isCancelled { self.error = error.localizedDescription }
                }
            }
        }
    }

    @ViewBuilder private var results: some View {
        if let error {
            Text(error)
            Button("Tentar novamente") { retry += 1 }
        } else if let page {
            CatalogPageContent(catalog: catalog, page: page, number: $number)
        } else {
            ProgressView("Buscando jogos")
        }
    }
}

private struct ConsoleGamesView: View {
    let catalog: CatalogClient
    let console: CatalogConsole
    @State private var number = 1
    @State private var page: CatalogPage?
    @State private var error: String?
    @State private var retry = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let error {
                    Text(error)
                    Button("Tentar novamente") { retry += 1 }
                } else if let page {
                    CatalogPageContent(catalog: catalog, page: page, number: $number)
                } else {
                    ProgressView("Carregando jogos")
                }
            }.padding()
        }
        .navigationTitle(console.name)
        .task(id: "\(number)-\(retry)") {
            page = nil
            error = nil
            do {
                let result = try await catalog.page(console: console, query: "", number: number)
                if !Task.isCancelled { page = result }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}

private struct CatalogPageContent: View {
    let catalog: CatalogClient
    let page: CatalogPage
    @Binding var number: Int

    var body: some View {
        if page.hasNext || page.number > 1 {
            HStack {
                Button("Anterior") { number -= 1 }.disabled(page.number == 1)
                Spacer()
                Text("Página \(page.number)")
                Spacer()
                Button("Próxima") { number += 1 }.disabled(!page.hasNext)
            }
        }
        if page.games.isEmpty { Text("Nenhum jogo encontrado.") }
        ForEach(page.games) { game in
            NavigationLink(value: game) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(game.title).font(.headline)
                    if let alternative = game.alternativeTitle { Text(alternative).font(.subheadline) }
                    Text(([game.console.name, game.console.format] + [game.year, game.developer].compactMap { $0 }).joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                    if case .available = catalog.state(for: game) {
                        Label("Na biblioteca", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.mint)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 7)
            }.buttonStyle(.plain)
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
        case let .interrupted(message, _):
            Label(message, systemImage: "exclamationmark.circle")
                .foregroundStyle(.secondary)
        }
    }
}
