import Foundation

public struct Track: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let game: String
    public let collection: String?
    public let sourceName: String

    public var format: PlayableFormat {
        PlayableFormat(rawValue: (sourceName as NSString).pathExtension.lowercased()) ?? .spc
    }

    public var trackIndex: Int {
        guard format.containsSubtracks else { return 0 }
        return Int(id.split(separator: "-").last ?? "") ?? 0
    }

    public var storageName: String { String(id.prefix(64)) + "." + format.rawValue }

    public init(id: String, title: String, game: String, collection: String?, sourceName: String) {
        self.id = id
        self.title = title
        self.game = game
        self.collection = collection
        self.sourceName = sourceName
    }
}

public struct ImportReport: Sendable {
    public let added: Int
    public let duplicates: Int
    public let issues: [String]

    public init(added: Int, duplicates: Int, issues: [String]) {
        self.added = added
        self.duplicates = duplicates
        self.issues = issues
    }
}

public struct AlbumMetadata: Codable, Hashable, Sendable {
    public let title: String
    public let alternativeTitle: String?
    public let releaseDate: String?
    public let manufacturer: String?
    public let platform: String
    public init(title: String, releaseDate: String?, manufacturer: String?, platform: String, alternativeTitle: String? = nil) {
        self.title = title
        self.alternativeTitle = alternativeTitle
        self.releaseDate = releaseDate
        self.manufacturer = manufacturer
        self.platform = platform
    }
}
