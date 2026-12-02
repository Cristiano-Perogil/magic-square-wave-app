import Foundation
import PlayerStorage

public enum CatalogConsole: String, CaseIterable, Identifiable, Hashable, Sendable {
    case snes, nes, megaDrive, masterSystem, nintendo64, wii, playstation, nintendoDS

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .snes: "Super Nintendo"
        case .nes: "NES / Famicom"
        case .megaDrive: "Mega Drive / Genesis"
        case .masterSystem: "Master System"
        case .nintendo64: "Nintendo 64"
        case .wii: "Nintendo Wii"
        case .playstation: "PlayStation"
        case .nintendoDS: "Nintendo DS"
        }
    }

    public var icon: String {
        switch self {
        case .snes: "gamecontroller.fill"
        case .nes: "dpad.fill"
        case .megaDrive: "gamecontroller"
        case .masterSystem: "rectangle.split.2x1.fill"
        case .nintendo64: "cube.fill"
        case .wii: "figure.tennis"
        case .playstation: "playstation.logo"
        case .nintendoDS: "rectangle.on.rectangle"
        }
    }

    public var format: String {
        switch self {
        case .snes: "SPC"
        case .nes: "NSF / NSFE"
        case .megaDrive, .masterSystem: "VGM / VGZ"
        case .nintendo64: "USF"
        case .wii: "BRSTM / BNS / AST"
        case .playstation: "PSF / miniPSF / FAG / XA"
        case .nintendoDS: "2SF / mini2SF"
        }
    }

    public var canImport: Bool {
        switch self {
        case .snes, .nes, .wii, .playstation, .nintendoDS: true
        case .megaDrive, .masterSystem, .nintendo64: false
        }
    }

    var archiveProfile: ArchiveProfile { self == .wii || self == .playstation ? .wii : .standard }
    var transferTimeout: TimeInterval { self == .wii || self == .playstation ? 15 * 60 : 120 }
}

public struct CatalogGame: Hashable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let alternativeTitle: String?
    public let console: CatalogConsole
    public let year: String?
    public let developer: String?
    public let sourceURL: URL

    /// Stable library key. Supply an existing key only for a verified equivalent edition.
    public let libraryKey: String

    public init(
        id: String,
        title: String,
        alternativeTitle: String? = nil,
        console: CatalogConsole,
        year: String? = nil,
        developer: String? = nil,
        sourceURL: URL,
        libraryKey: String? = nil
    ) {
        self.id = id
        self.title = title
        self.alternativeTitle = alternativeTitle
        self.console = console
        self.year = year
        self.developer = developer
        self.sourceURL = sourceURL
        self.libraryKey = libraryKey ?? id
    }
}

public struct CatalogPage: Sendable {
    public let games: [CatalogGame]
    public let number: Int
    public let hasNext: Bool

    public init(
        games: [CatalogGame],
        number: Int,
        hasNext: Bool
    ) {
        self.games = games
        self.number = number
        self.hasNext = hasNext
    }
}

public struct CatalogTrack: Identifiable, Sendable {
    public let id: Int
    public let number: String?
    public let title: String
    public let duration: String?

    public init(
        id: Int,
        number: String? = nil,
        title: String,
        duration: String? = nil
    ) {
        self.id = id
        self.number = number
        self.title = title
        self.duration = duration
    }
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

    public init(
        game: CatalogGame,
        releaseDate: String? = nil,
        publisher: String? = nil,
        rippedBy: String? = nil,
        taggedBy: String? = nil,
        tracks: [CatalogTrack],
        archive: URL? = nil
    ) {
        self.game = game
        self.releaseDate = releaseDate
        self.publisher = publisher
        self.rippedBy = rippedBy
        self.taggedBy = taggedBy
        self.tracks = tracks
        self.archive = archive
    }
}

public enum CatalogAlbumAvailability: Equatable, Sendable {
    case absent, complete, needsRestoration
}

public enum CatalogDownloadState: Equatable, Sendable {
    case ready
    case downloading(bytes: Int64, expected: Int64?)
    case importing
    case normalizingTitles
    case available(issues: [String])
    case interrupted(message: String, canResume: Bool, issues: [String] = [])

    public var issues: [String] {
        switch self {
        case let .available(issues), let .interrupted(_, _, issues): issues
        case .ready, .downloading, .importing, .normalizingTitles: []
        }
    }

    public var isActive: Bool {
        switch self {
        case .downloading, .importing, .normalizingTitles: true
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
        case let .http(status): "A fonte respondeu com erro HTTP \(status)."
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
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys) == ["version", "consoles"],
              let config = try? JSONDecoder().decode(Self.self, from: data),
              config.version == 1,
              config.consoles.keys.allSatisfy({ CatalogConsole(rawValue: $0) != nil }) else {
            throw CatalogError.invalidConfiguration
        }
        return CatalogConsole.allCases.filter { config.consoles[$0.rawValue] == true }
    }
}
