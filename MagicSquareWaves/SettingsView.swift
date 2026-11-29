import SwiftUI

struct SettingsView: View {
    let model: PlayerViewModel

    var body: some View {
        NavigationStack {
            Form {
                Section("Reprodução") {
                    Toggle("Loop de faixas", isOn: Binding(
                        get: { model.loopEnabled },
                        set: model.setLoopEnabled
                    ))
                    .toggleStyle(.switch)
                    .accessibilityIdentifier("playback-loop-setting")
                }
                Section("Integrações") {
                    NavigationLink {
                        ArtworkSettingsView(model: model)
                    } label: {
                        Label("Capas do SteamGridDB", systemImage: "photo")
                    }
                    .accessibilityIdentifier("artwork-settings-link")
                }
            }
            .navigationTitle("Configurações")
        }
    }
}
