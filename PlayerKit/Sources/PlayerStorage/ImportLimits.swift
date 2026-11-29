import Foundation

enum ImportError: LocalizedError {
    case invalidConfiguration
    case unsupportedFile
    case invalidArchive
    case unsafeArchive
    case limitExceeded
    case noTracks([String])

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration: "Os limites de importação estão indisponíveis."
        case .unsupportedFile: "Selecione um SPC ou um ZIP com faixas SPC."
        case .invalidArchive: "Não foi possível ler o ZIP. O pacote pode estar corrompido ou protegido."
        case .unsafeArchive: "O ZIP contém um caminho inválido, um link ou outro arquivo compactado."
        case .limitExceeded: "O arquivo excede os limites de importação."
        case let .noTracks(issues):
            (["Nenhuma faixa SPC válida foi encontrada."] + issues).joined(separator: "\n")
        }
    }
}

struct ImportLimits: Decodable {
    let version: Int
    let archiveBytes: Int
    let expandedBytes: Int
    let entryBytes: Int
    let entries: Int

    static func load() throws -> Self {
        guard let url = Bundle.module.url(forResource: "ImportLimits", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let limits = try? JSONDecoder().decode(Self.self, from: data),
              limits.version == 1,
              (1...32 * 1_024 * 1_024).contains(limits.archiveBytes),
              (1...64 * 1_024 * 1_024).contains(limits.expandedBytes),
              (1...min(limits.expandedBytes, 8 * 1_024 * 1_024)).contains(limits.entryBytes),
              (1...512).contains(limits.entries) else {
            throw ImportError.invalidConfiguration
        }
        return limits
    }
}
