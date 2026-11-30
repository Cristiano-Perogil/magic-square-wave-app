import SwiftUI

struct AIPlaylistView: View {
    let player: PlayerViewModel
    let model: AIPlaylistModel
    let acceptRelationship: (String, String, String) async throws -> Void
    let use: (PlaylistReview) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var review: PlaylistReview?
    @State private var showingReview = false

    var body: some View {
        @Bindable var model = model
        let request = model.request(for: player.games)
        Form {
            Section {
                Text("O modelo local da Apple sugere faixas a partir de fontes de gameplay. Podem ocorrer lacunas ou associações incorretas.")
                    .font(AppFont.secondary)
                    .foregroundStyle(AppColor.secondaryText)
                TextField("Descreva a playlist", text: $model.text, axis: .vertical)
                    .lineLimit(4...10)
                    .disabled(model.progress != nil)
                    .accessibilityIdentifier("ai-playlist-prompt")
            }
            Section {
                if request.ambiguous {
                    Label("Há mais de um jogo com esse nome. Inclua a plataforma no pedido.", systemImage: "info.circle")
                } else if request.games.isEmpty {
                    Label("Use jogos que já estejam na biblioteca.", systemImage: "music.note")
                } else {
                    ForEach(request.games) { game in Label(game.name, systemImage: "checkmark.circle") }
                    if request.hasPortal && !request.isReady {
                        Text("Informe dois jogos locais e a fase de origem do portal.")
                    }
                }
                if request.hasPortal, request.isReady, request.continuation == nil {
                    Picker("Depois do portal", selection: $model.continuation) {
                        ForEach(PortalContinuation.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .disabled(model.progress != nil)
                }
            }
            if let progress = model.progress {
                Section {
                    LoadingIndicator(progress.rawValue)
                        .accessibilityIdentifier("ai-playlist-progress")
                }
            }
            if let error = model.error {
                Section {
                    Label(error, systemImage: "exclamationmark.circle")
                        .foregroundStyle(AppColor.secondaryText)
                }
            }
        }
        .navigationTitle("Criar com IA")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Voltar") {
                    model.cancel()
                    dismiss()
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            PrimaryActionFooter {
                model.start(request: request) { result in
                    review = result
                    showingReview = true
                }
            } label: {
                Label(model.error == nil ? "Gerar playlist" : "Tentar novamente", systemImage: "sparkles")
            }
            .disabled(!request.isReady || model.progress != nil || !model.isAvailable)
            .accessibilityIdentifier("generate-ai-playlist")
        }
        .navigationDestination(isPresented: $showingReview) {
            if let review {
                PlaylistSuggestionsView(review: review, player: player, accept: acceptRelationship) { result in
                    use(result)
                    dismiss()
                }
            }
        }
        .onDisappear(perform: model.cancel)
    }
}
