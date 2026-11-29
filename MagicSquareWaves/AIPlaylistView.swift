import Observation
import PlayerCatalog
import PlayerDomain
import SwiftUI

@MainActor @Observable
final class AIPlaylistModel {
    var text = ""
    var continuation = PortalContinuation.resume
    var progress: PlaylistGenerator.Progress?
    var error: String?
    var task: Task<Void, Never>?

    func request(for games: [LibraryGame]) -> PlaylistRequest {
        PlaylistRequest(text: text, installed: games)
    }

    func start(
        request: PlaylistRequest, generator: PlaylistGenerator,
        completion: @escaping (PlaylistReview) -> Void
    ) {
        guard task == nil else { return }
        error = nil
        progress = .research
        let route = request.continuation ?? continuation
        task = Task { [weak self] in
            guard let self else { return }
            defer { progress = nil; task = nil }
            do {
                let result = try await generator.generate(request, continuation: route) { self.progress = $0 }
                try Task.checkCancellation()
                completion(result)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    func cancel() { task?.cancel() }
}

struct AIPlaylistView: View {
    let player: PlayerViewModel
    let catalog: CatalogClient
    let model: AIPlaylistModel
    let use: (PlaylistReview) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var review: PlaylistReview?
    @State private var showingReview = false

    var body: some View {
        @Bindable var model = model
        let request = model.request(for: player.games)
        Form {
            Section {
                Text("O modelo local da Apple sugere faixas a partir de fontes de gameplay. Podem ocorrer lacunas ou associações incorretas.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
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
                    HStack(alignment: .center) {
                        ProgressView()
                            .accessibilityHidden(true)
                        Text(progress.rawValue)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .id(progress)
                            .transition(.opacity)
                    }
                    .animation(reduceMotion ? nil : .easeInOut, value: progress)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("ai-playlist-progress")
                }
            }
            if let error = model.error {
                Section {
                    Label(error, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary)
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
            Button {
                model.start(request: request, generator: PlaylistGenerator(catalog: catalog, relationships: player.relationships)) { result in
                    review = result
                    showingReview = true
                }
            } label: {
                Label(model.error == nil ? "Gerar playlist" : "Tentar novamente", systemImage: "sparkles")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryActionButtonStyle())
            .controlSize(.large)
            .frame(maxWidth: .infinity)
            .padding(12)
            .background(.bar)
            .disabled(!request.isReady || model.progress != nil || !PlaylistGenerator.isAvailable)
            .accessibilityIdentifier("generate-ai-playlist")
        }
        .navigationDestination(isPresented: $showingReview) {
            if let review {
                PlaylistSuggestionsView(review: review, player: player) { result in
                    use(result)
                    dismiss()
                }
            }
        }
        .onDisappear(perform: model.cancel)
    }
}
