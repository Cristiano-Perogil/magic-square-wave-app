import Foundation
import Security
import SwiftUI

enum ArtworkCredentials {
    private static let service = "dev.magic-square-waves.steamgriddb"

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "api-key"
        ]
    }

    static func key() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String) throws {
        let data = Data(key.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            try check(SecItemAdd(item as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}

struct ArtworkSettingsView: View {
    let model: PlayerViewModel
    @State private var key = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if model.hasArtworkKey {
                        Button("Cancelar integração", role: .destructive, action: model.removeArtworkKey)
                    } else {
                        Link(destination: URL(string: "https://www.steamgriddb.com/profile/preferences/api")!) {
                            Label("Gerar chave no SteamGridDB", systemImage: "arrow.up.right")
                        }
                        SecureField("Chave da API", text: $key)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit(saveKey)
                        Button("Salvar chave", action: saveKey)
                            .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    Text("Capas do SteamGridDB")
                } footer: {
                    Text(model.hasArtworkKey ? "Chave configurada neste aparelho." : "Configure uma chave para buscar capas ao adicionar álbuns.")
                }
            }
            .navigationTitle("Configurações")
        }
    }

    private func saveKey() {
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.saveArtworkKey(key)
        if model.hasArtworkKey { key = "" }
    }
}
