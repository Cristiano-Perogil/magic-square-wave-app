import Foundation

public enum CatalogConsole: String, CaseIterable, Identifiable, Hashable, Sendable {
    case snes, nes, megaDrive, masterSystem, nintendo64

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .snes: "Super Nintendo"
        case .nes: "NES / Famicom"
        case .megaDrive: "Mega Drive / Genesis"
        case .masterSystem: "Master System"
        case .nintendo64: "Nintendo 64"
        }
    }

    public var icon: String {
        switch self {
        case .snes: "gamecontroller.fill"
        case .nes: "dpad.fill"
        case .megaDrive: "gamecontroller"
        case .masterSystem: "rectangle.split.2x1.fill"
        case .nintendo64: "cube.fill"
        }
    }

    public var format: String {
        switch self {
        case .snes: "SPC"
        case .nes: "NSF / NSFE"
        case .megaDrive, .masterSystem: "VGM / VGZ"
        case .nintendo64: "USF"
        }
    }

    public var canImport: Bool { self == .snes || self == .nes }

    var sourcePath: String {
        switch self {
        case .snes: "nintendo-snes-spc"
        case .nes: "nintendo-nes-nsf"
        case .megaDrive: "sega-mega-drive-genesis"
        case .masterSystem: "sega-master-system-vgm"
        case .nintendo64: "nintendo-64-usf"
        }
    }

    var searchID: String {
        switch self {
        case .snes: "2"
        case .nes: "1"
        case .megaDrive: "8"
        case .masterSystem: "7"
        case .nintendo64: "10"
        }
    }
}

public struct CatalogGame: Hashable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let alternativeTitle: String?
    public let console: CatalogConsole
    public let year: String?
    public let developer: String?
    public let sourceURL: URL
}

public struct CatalogPage: Sendable {
    public let games: [CatalogGame]
    public let number: Int
    public let hasNext: Bool
}

public struct CatalogTrack: Identifiable, Sendable {
    public let id: Int
    public let number: String?
    public let title: String
    public let duration: String?
}

public struct CatalogAlbum: Sendable {
    public let game: CatalogGame
    public let releaseDate: String?
    public let publisher: String?
    public let rippedBy: String?
    public let taggedBy: String?
    public let tracks: [CatalogTrack]
    let archive: URL?

    public var canDownload: Bool { game.console.canImport && archive != nil }
}

public enum CatalogDownloadState: Equatable, Sendable {
    case ready
    case downloading(bytes: Int64, expected: Int64?)
    case importing
    case available(issues: [String])
    case interrupted(message: String, canResume: Bool)

    public var isActive: Bool {
        switch self {
        case .downloading, .importing: true
        default: false
        }
    }
}

enum CatalogError: LocalizedError {
    case invalidConfiguration, invalidPage, invalidAddress, unavailable, invalidArchive, sizeLimit
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration: "A configuração de consoles do catálogo é inválida."
        case .invalidPage: "Não foi possível ler a página do catálogo."
        case .invalidAddress: "O endereço informado pela fonte é inválido."
        case .unavailable: "O pacote original deste álbum está indisponível."
        case .invalidArchive: "O servidor não retornou um arquivo ZIP."
        case .sizeLimit: "O arquivo excede o limite de importação da Biblioteca."
        case let .http(status): "O Zophar’s Domain respondeu com erro HTTP \(status)."
        }
    }
}

struct CatalogConfiguration: Decodable {
    let version: Int
    let consoles: [String: Bool]

    static func load() throws -> [CatalogConsole] {
        guard let url = Bundle.module.url(forResource: "CatalogConsoles", withExtension: "json") else {
            throw CatalogError.invalidConfiguration
        }
        return try parse(Data(contentsOf: url))
    }

    static func parse(_ data: Data) throws -> [CatalogConsole] {
        guard let config = try? JSONDecoder().decode(Self.self, from: data),
              config.version == 1,
              config.consoles.keys.allSatisfy({ CatalogConsole(rawValue: $0) != nil }) else {
            throw CatalogError.invalidConfiguration
        }
        return CatalogConsole.allCases.filter { config.consoles[$0.rawValue] == true }
    }
}
