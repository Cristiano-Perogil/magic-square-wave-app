import Foundation

public struct PlaylistEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let albumID: String
    public let trackID: String
    public let duration: TimeInterval?

    public init(id: UUID = UUID(), albumID: String, trackID: String, duration: TimeInterval? = nil) {
        self.id = id
        self.albumID = albumID
        self.trackID = trackID
        self.duration = duration
    }
}

public struct SavedPlaylist: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public var artwork: Data?
    public var entries: [PlaylistEntry]

    public init(id: UUID = UUID(), title: String = "", artwork: Data? = nil, entries: [PlaylistEntry] = []) {
        self.id = id
        self.title = title
        self.artwork = artwork
        self.entries = entries
    }
}
