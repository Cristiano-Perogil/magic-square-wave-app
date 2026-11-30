import Foundation

public struct ArtworkGame: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let year: Int?

    public init(id: String, name: String, year: Int?) {
        self.id = id
        self.name = name
        self.year = year
    }
}

public struct ArtworkPreview: Sendable {
    public let reference: URL
    public let jpeg: Data

    public init(reference: URL, jpeg: Data) {
        self.reference = reference
        self.jpeg = jpeg
    }
}

public protocol ArtworkProvider: Sendable {
    var name: String { get }
    var integrationURL: URL { get }
    func findGames(_ title: String, key: String) async throws -> [ArtworkGame]
    func preview(for game: ArtworkGame, key: String) async throws -> ArtworkPreview?
    func artwork(for game: ArtworkGame, reference: URL?, key: String) async throws -> Data?
}
