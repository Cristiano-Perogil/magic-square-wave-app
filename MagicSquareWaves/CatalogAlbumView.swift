import PlayerCatalog
import SwiftUI

struct CatalogAlbumView: View {
    let catalog: CatalogClient
    let game: CatalogGame
    @Environment(\.dismiss) private var dismiss
    @State private var album: CatalogAlbum?
    @State private var error: String?
    @State private var retry = 0

    private var state: CatalogDownloadState { catalog.state(for: game) }

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 15) {
                    Image(systemName: game.console.icon)
                        .font(.title2)
                        .foregroundStyle(.mint)
                        .frame(width: 52, height: 52)
                        .background(.mint.opacity(0.13), in: .rect(cornerRadius: 14))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(album?.game.title ?? game.title).font(.title2.bold())
                        Text("\(game.console.name) · \(game.console.format)")
                            .foregroundStyle(.secondary)
                    }
                }
                CatalogTransferStatus(state: state)
                if case let .available(issues) = state {
                    ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                        Text(issue).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if let album {
                metadata(album)
                Section("Faixas \(album.tracks.count)") {
                    ForEach(album.tracks) { track in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            if let number = track.number {
                                Text(number).monospacedDigit().foregroundStyle(.secondary)
                            }
                            Text(track.title)
                            Spacer()
                            if let duration = track.duration {
                                Text(duration).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if album.tracks.isEmpty {
                        Text("A fonte não informou faixas.").foregroundStyle(.secondary)
                    }
                }
            } else if let error {
                Section {
                    Text(error).foregroundStyle(.secondary)
                    Button("Tentar carregar novamente") { retry += 1 }
                }
            } else {
                ProgressView("Carregando álbum")
            }
        }
        .navigationTitle(game.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            actions
        }
        .task(id: retry) { await load() }
    }

    private func metadata(_ album: CatalogAlbum) -> some View {
        Section("Sobre o álbum") {
            if let title = album.game.alternativeTitle { LabeledContent("Nome alternativo", value: title) }
            if let date = album.releaseDate ?? album.game.year { LabeledContent("Lançamento", value: date) }
            if let developer = album.game.developer { LabeledContent("Desenvolvedora", value: developer) }
            if let publisher = album.publisher { LabeledContent("Publicadora", value: publisher) }
            if let ripper = album.rippedBy { LabeledContent("Extração", value: ripper) }
            if let tagger = album.taggedBy { LabeledContent("Tags", value: tagger) }
            Link("Abrir no \(catalog.sourceName)", destination: game.sourceURL)
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            if !game.console.canImport {
                Text("Reprodução de \(game.console.format) ainda indisponível.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if let album, !album.canDownload {
                Text("Pacote original indisponível.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if let active = catalog.activeDownload, active.id != game.id {
                Text("Baixando \(active.title).")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Button {
                guard let album else { return }
                if case .interrupted = state {
                    catalog.resume(album)
                } else {
                    catalog.download(album)
                }
            } label: {
                Text(primaryTitle).frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.glassProminent)
            .disabled(!canStart)
            .accessibilityIdentifier("catalog-add-to-library")

            Button {
                dismiss()
            } label: {
                Text("Fechar").frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("catalog-close-album")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var canStart: Bool {
        guard album?.canDownload == true, catalog.activeDownload == nil else { return false }
        switch state {
        case .ready, .interrupted: return true
        default: return false
        }
    }

    private var primaryTitle: String {
        switch state {
        case .ready: "Adicionar à biblioteca"
        case .downloading: "Baixando"
        case .importing: "Importando"
        case .available: "Na biblioteca"
        case let .interrupted(_, canResume): canResume ? "Retomar download" : "Tentar novamente"
        }
    }

    private func load() async {
        error = nil
        do {
            let result = try await catalog.album(for: game)
            if !Task.isCancelled { album = result }
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
