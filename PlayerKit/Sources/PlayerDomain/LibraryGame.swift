import Foundation

public struct LibraryGame: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let platform: String
    public let tracks: [Track]
    public let metadata: AlbumMetadata?

    public init(id: String, name: String, platform: String, tracks: [Track], metadata: AlbumMetadata?) {
        self.id = id
        self.name = name
        self.platform = platform
        self.tracks = tracks
        self.metadata = metadata
    }
}
