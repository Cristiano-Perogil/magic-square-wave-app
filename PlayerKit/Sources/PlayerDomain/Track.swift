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
        guard format.usesStorageIndex else { return 0 }
        return Int(id.split(separator: "-").last ?? "") ?? 0
    }

    public func withTitle(_ title: String) -> Track {
        Track(id: id, title: title, game: game, collection: collection, sourceName: sourceName)
    }

    public var storageName: String { String(id.prefix(64)) + "." + format.storageExtension }

    public init(id: String, title: String, game: String, collection: String?, sourceName: String) {
        self.id = id
        self.title = title
        self.game = game
        self.collection = collection
        self.sourceName = sourceName
    }
}

public struct TrackTitleInput: Sendable {
    public let tracks: [Track]
    public let embeddedTitleTrackIDs: Set<String>
    public let playlists: [Data]

    public init(tracks: [Track], embeddedTitleTrackIDs: Set<String> = [], playlists: [Data] = []) {
        self.tracks = tracks
        self.embeddedTitleTrackIDs = embeddedTitleTrackIDs
        self.playlists = playlists
    }
}

public struct ImportReport: Sendable {
    public let added: Int
    public let duplicates: Int
    public let issues: [String]
    public let titleNormalizationFailed: Bool

    public init(added: Int, duplicates: Int, issues: [String], titleNormalizationFailed: Bool = false) {
        self.added = added
        self.duplicates = duplicates
        self.issues = issues
        self.titleNormalizationFailed = titleNormalizationFailed
    }
}

public struct AlbumMetadata: Codable, Hashable, Sendable {
    public let title: String
    public let alternativeTitle: String?
    public let releaseDate: String?
    public let manufacturer: String?
    public let platform: String
    public let trackTitles: [String: String]?

    public init(
        title: String, releaseDate: String?, manufacturer: String?, platform: String,
        alternativeTitle: String? = nil, trackTitles: [String: String]? = nil
    ) {
        self.title = title
        self.alternativeTitle = alternativeTitle
        self.releaseDate = releaseDate
        self.manufacturer = manufacturer
        self.platform = platform
        self.trackTitles = trackTitles
    }
}
