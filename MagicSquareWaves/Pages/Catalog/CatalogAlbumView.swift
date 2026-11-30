import PlayerCatalog
import SwiftUI

struct CatalogAlbumView: View {
    let sourceName: String
    let model: CatalogAlbumModel

    private var game: CatalogGame { model.game }

    var body: some View {
        let request = model.request
        let state = model.downloadState
        let issues = state.issues
        List {
            Section {
                HStack(alignment: .top, spacing: 15) {
                    Image(systemName: game.console.icon)
                        .font(AppFont.sectionIcon)
                        .foregroundStyle(AppColor.accent)
                        .frame(width: 52, height: 52)
                        .background(AppColor.accent.opacity(0.13), in: .rect(cornerRadius: 14))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(model.album?.game.title ?? game.title).font(AppFont.collectionTitle)
                        Text("\(game.console.name) · \(game.console.format)")
                            .foregroundStyle(AppColor.secondaryText)
                            .accessibilityIdentifier("catalog-album-subtitle")
                        if model.canStartDownload {
                            downloadButton
                        }
                    }
                }
                if let explanation = model.downloadExplanation {
                    Text(explanation).font(AppFont.footnote).foregroundStyle(AppColor.secondaryText)
                }
                CatalogTransferStatus(state: state)
                if !issues.isEmpty {
                    NavigationLink(value: CatalogRoute.importIssues) {
                        Label(
                            issues.count == 1 ? "1 aviso de importação" : "\(issues.count) avisos de importação",
                            systemImage: "exclamationmark.triangle"
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityIdentifier("catalog-import-issues")
                }
            }
            if case let .loaded(album) = model.content {
                metadata(album)
                Section("Faixas \(album.tracks.count)") {
                    ForEach(album.tracks) { track in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            if let number = track.number {
                                Text(number).monospacedDigit().foregroundStyle(AppColor.secondaryText)
                            }
                            Text(track.title)
                            Spacer()
                            if let duration = track.duration {
                                Text(duration).monospacedDigit().foregroundStyle(AppColor.secondaryText)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if album.tracks.isEmpty {
                        Text("A fonte não informou faixas.").foregroundStyle(AppColor.secondaryText)
                    }
                }
            } else if case let .failure(message) = model.content {
                Section {
                    Text(message).foregroundStyle(AppColor.secondaryText)
                    Button("Tentar carregar novamente", action: model.retryLoading)
                }
            } else {
                LoadingIndicator("Carregando álbum")
            }
        }
        .navigationTitle(game.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: request) { await model.load(request) }
    }

    private func metadata(_ album: CatalogAlbum) -> some View {
        Section("Sobre o álbum") {
            if let title = album.game.alternativeTitle { LabeledContent("Nome alternativo", value: title) }
            if let date = album.releaseDate ?? album.game.year { LabeledContent("Lançamento", value: date) }
            if let developer = album.game.developer { LabeledContent("Desenvolvedora", value: developer) }
            if let publisher = album.publisher { LabeledContent("Publicadora", value: publisher) }
            if let ripper = album.rippedBy { LabeledContent("Extração", value: ripper) }
            if let tagger = album.taggedBy { LabeledContent("Tags", value: tagger) }
            Link("Abrir no \(sourceName)", destination: game.sourceURL)
        }
    }

    private var downloadButton: some View {
        Button("Baixar", action: model.startDownload)
            .buttonStyle(PrimaryActionButtonStyle(compact: true))
            .accessibilityHint(model.downloadHint)
            .accessibilityIdentifier("catalog-add-to-library")
    }
}
