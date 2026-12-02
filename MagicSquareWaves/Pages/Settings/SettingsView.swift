import SwiftUI

struct SettingsView: View {
    let model: PlayerViewModel
    let artwork: LibraryArtworkModel

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Loop de faixas", isOn: Binding(
                        get: { model.loopEnabled },
                        set: model.setLoopEnabled
                    ))
                    .toggleStyle(.switch)
                    .accessibilityIdentifier("playback-loop-setting")
                    Toggle("Avançar ao fim da faixa", isOn: Binding(
                        get: { model.advanceAfterTrack },
                        set: model.setAdvanceAfterTrack
                    ))
                    .accessibilityIdentifier("playback-advance-setting")
                } header: {
                    Text("Reprodução")
                } footer: {
                    Text("Quando a faixa termina, toque a próxima do álbum ou da playlist automaticamente.")
                }
                Section("Integrações") {
                    NavigationLink {
                        ArtworkSettingsView(model: artwork)
                    } label: {
                        Label("Capas do \(artwork.providerName)", systemImage: "photo")
                    }
                    .accessibilityIdentifier("artwork-settings-link")
                }
            }
            .navigationTitle("Configurações")
        }
    }
}
