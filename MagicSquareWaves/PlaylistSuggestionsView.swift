import PlayerDomain
import SwiftUI

struct PlaylistSuggestionsView: View {
    let player: PlayerViewModel
    let finish: (PlaylistReview) -> Void
    @State private var model: PlaylistSuggestionsModel

    init(review: PlaylistReview, player: PlayerViewModel, finish: @escaping (PlaylistReview) -> Void) {
        self.player = player
        self.finish = finish
        _model = State(initialValue: PlaylistSuggestionsModel(review: review, games: player.games,
            save: { album, key, track in
                try await player.acceptRelationship(albumID: album, key: key, trackID: track)
            }))
    }

    var body: some View {
        List {
            Section {
                Text("Confira as sugestões ouvindo uma prévia e aceite as associações desejadas.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.review.uncertain, id: \.key) { cue in
                NavigationLink {
                    SuggestionCandidatesView(cue: cue, player: player, model: model)
                } label: {
                    VStack(alignment: .leading) {
                        Text(cue.label)
                        if let chosen = model.review.choices[cue.key] {
                            Text(chosen.track.title).foregroundStyle(.secondary)
                        } else if let suggestion = model.suggestion(for: cue) {
                            Text("Sugestão: \(suggestion.track.title)").foregroundStyle(.secondary)
                        } else {
                            Text("Escolha uma faixa").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Revisar associações")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button { finish(model.completedReview()) } label: {
                Text("Continuar").frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryActionButtonStyle())
            .controlSize(.large)
            .padding()
            .background(.bar)
            .disabled(model.review.entries.isEmpty)
        }
        .onDisappear { Task { await player.stopSuggestion() } }
    }
}

private struct SuggestionCandidatesView: View {
    let cue: PlaylistCampaign.Cue
    let player: PlayerViewModel
    let model: PlaylistSuggestionsModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                Text(cue.label).font(.headline)
                Text("A prévia reproduz até 20 segundos.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(model.tracks(for: cue)) { track in
                VStack(alignment: .leading, spacing: 8) {
                    Text(track.title)
                    if model.suggestion(for: cue)?.track.id == track.id {
                        Text("Sugestão da IA").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Ouvir prévia", systemImage: "play.circle") {
                            Task {
                                do { try await player.previewSuggestion(track) }
                                catch { model.error = error.localizedDescription }
                            }
                        }
                        Spacer()
                        Button("Aceitar") {
                            Task {
                                if await model.accept(track, for: cue) {
                                    await player.stopSuggestion()
                                    dismiss()
                                }
                            }
                        }
                        .buttonStyle(PrimaryActionButtonStyle())
                        .disabled(model.isSaving || model.review.choices[cue.key]?.track.id == track.id)
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle("Escolher faixa")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Não foi possível concluir", isPresented: Binding(
            get: { model.error != nil }, set: { if !$0 { model.error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.error ?? "") }
        .onDisappear { Task { await player.stopSuggestion() } }
    }
}
