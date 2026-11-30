import SwiftUI
import PlayerDomain

struct PlaylistSuggestionsView: View {
    let player: PlayerViewModel
    let finish: (PlaylistReview) -> Void
    @State private var model: PlaylistSuggestionsModel

    init(
        review: PlaylistReview, player: PlayerViewModel,
        accept: @escaping (String, String, String) async throws -> Void, finish: @escaping (PlaylistReview) -> Void) {
        self.player = player
        self.finish = finish
        _model = State(initialValue: PlaylistSuggestionsModel(review: review, games: player.games,
            save: { album, key, track in
                try await accept(album, key, track)
            }))
    }

    var body: some View {
        List {
            Section {
                Text("Confira as sugestões ouvindo uma prévia e aceite as associações desejadas.")
                    .foregroundStyle(AppColor.secondaryText)
            }
            ForEach(model.review.uncertain, id: \.key) { cue in
                NavigationLink {
                    SuggestionCandidatesView(cue: cue, player: player, model: model)
                } label: {
                    VStack(alignment: .leading) {
                        Text(cue.label)
                        if let chosen = model.review.choices[cue.key] {
                            Text(chosen.track.title).foregroundStyle(AppColor.secondaryText)
                        } else if let suggestion = model.suggestion(for: cue) {
                            Text("Sugestão: \(suggestion.track.title)").foregroundStyle(AppColor.secondaryText)
                        } else {
                            Text("Escolha uma faixa").foregroundStyle(AppColor.secondaryText)
                        }
                    }
                }
            }
        }
        .navigationTitle("Revisar associações")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            PrimaryActionFooter { finish(model.completedReview()) } label: {
                Text("Continuar")
            }
            .disabled(model.review.entries.isEmpty)
        }
        .onDisappear { Task { await player.stopSuggestion() } }
    }
}
