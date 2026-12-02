import Foundation

package enum ImportError: LocalizedError, Equatable {
    case invalidConfiguration
    case unsupportedFile
    case invalidArchive
    case unsafeArchive
    case limitExceeded
    case incompleteRestoration
    case noTracks([String])

    package var errorDescription: String? {
        switch self {
        case .invalidConfiguration: "Os limites de importação estão indisponíveis."
        case .unsupportedFile: "Selecione uma faixa compatível ou um pacote ZIP ou 7z."
        case .invalidArchive: "Não foi possível ler o pacote. O arquivo pode estar corrompido, protegido ou usar compressão incompatível."
        case .unsafeArchive: "O pacote contém um caminho inválido, um link ou outro arquivo compactado."
        case .limitExceeded: "O arquivo excede os limites de importação."
        case .incompleteRestoration: "O pacote baixado não contém todas as faixas necessárias para restaurar o álbum."
        case let .noTracks(issues):
            (["Nenhuma faixa válida foi encontrada."] + issues).joined(separator: "\n")
        }
    }
}

public enum ArchiveProfile: String, Sendable {
    case standard
    case largeArchive = "wii"
}

struct ImportLimits: Decodable {
    let archiveBytes: Int
    let expandedBytes: Int
    let entryBytes: Int
    let entries: Int

    fileprivate func isValid(within maximum: Self) -> Bool {
        (1...maximum.archiveBytes).contains(archiveBytes)
            && (1...maximum.expandedBytes).contains(expandedBytes)
            && (1...min(expandedBytes, maximum.entryBytes)).contains(entryBytes)
            && (1...maximum.entries).contains(entries)
    }
}

struct ImportPolicies: Decodable {
    let version: Int
    let standard: ImportLimits
    let wii: ImportLimits

    subscript(profile: ArchiveProfile) -> ImportLimits {
        switch profile {
        case .standard: standard
        case .largeArchive: wii
        }
    }

    static func load() throws -> Self {
        let standard = ImportLimits(archiveBytes: 32 << 20, expandedBytes: 64 << 20, entryBytes: 8 << 20, entries: 512)
        let wii = ImportLimits(
            archiveBytes: 2_000_000_000, expandedBytes: 4_000_000_000, entryBytes: 32 << 20, entries: 512
        )
        guard let url = Bundle.module.url(forResource: "ImportLimits", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let policies = try? JSONDecoder().decode(Self.self, from: data),
              policies.version == 2, policies.standard.isValid(within: standard), policies.wii.isValid(within: wii) else {
            throw ImportError.invalidConfiguration
        }
        return policies
    }
}
