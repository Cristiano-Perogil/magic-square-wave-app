import SwiftUI

struct SuggestionCandidatesView: View {
    let cue: PlaylistCampaign.Cue
    let player: PlayerViewModel
    let model: PlaylistSuggestionsModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                Text(cue.label).font(AppFont.headline)
                Text("A prévia reproduz até 20 segundos.").font(AppFont.secondary).foregroundStyle(AppColor.secondaryText)
            }
            ForEach(model.tracks(for: cue)) { track in
                VStack(alignment: .leading, spacing: 8) {
                    Text(track.title)
                    if model.suggestion(for: cue)?.track.id == track.id {
                        Text("Sugestão da IA").font(AppFont.caption).foregroundStyle(AppColor.secondaryText)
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
