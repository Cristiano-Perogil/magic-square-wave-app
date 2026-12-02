import Foundation

public struct LibraryGame: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let platform: String
    public let tracks: [Track]
    public let metadata: AlbumMetadata?
    public let trackAliases: [String: String]

    public var console: ConsolePresentation? {
        ConsolePresentation.allCases.first { $0.name == platform } ?? tracks.first?.format.console
    }

    public init(
        id: String, name: String, platform: String, tracks: [Track], metadata: AlbumMetadata?,
        trackAliases: [String: String] = [:]
    ) {
        self.id = id
        self.name = name
        self.platform = platform
        self.tracks = tracks
        self.metadata = metadata
        self.trackAliases = trackAliases
    }
}
