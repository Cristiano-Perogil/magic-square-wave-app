import SwiftUI

struct ArtworkSettingsView: View {
    let model: LibraryArtworkModel
    @State private var key = ""

    var body: some View {
        Form {
            Section {
                if model.hasArtworkKey {
                    Button("Cancelar integração", role: .destructive, action: model.removeArtworkKey)
                } else {
                    Link(destination: model.integrationURL) {
                        Label("Gerar chave no \(model.providerName)", systemImage: "arrow.up.right")
                    }
                    SecureField("Chave da API", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(saveKey)
                    Button("Salvar chave", action: saveKey)
                        .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } footer: {
                Text(model.hasArtworkKey ? "Chave configurada neste aparelho." : "Configure uma chave para buscar capas ao adicionar álbuns.")
            }
        }
        .navigationTitle("Capas do \(model.providerName)")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func saveKey() {
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.saveArtworkKey(key)
        if model.hasArtworkKey { key = "" }
    }
}
