import Foundation
import ImageIO
import UniformTypeIdentifiers

public actor SteamGridDB: ArtworkProvider {
    public nonisolated let name = "SteamGridDB"
    public nonisolated let integrationURL = URL(string: "https://www.steamgriddb.com/profile/preferences/api")!

    public struct Game: Decodable, Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let releaseDate: Double?

        public var year: Int? {
            guard let releaseDate, releaseDate > 0, releaseDate < 4_102_444_800 else { return nil }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            return calendar.component(.year, from: Date(timeIntervalSince1970: releaseDate))
        }

        var artworkGame: ArtworkGame { ArtworkGame(id: String(id), name: name, year: year) }
    }

    public enum ArtworkError: LocalizedError {
        case unauthorized, unavailable, invalidImage

        public var errorDescription: String? {
            switch self {
            case .unauthorized: "Confira a chave do SteamGridDB em Configurações."
            case .unavailable: "O SteamGridDB está indisponível. Tente novamente mais tarde."
            case .invalidImage: "A imagem recebida não é uma capa quadrada válida."
            }
        }
    }

    private struct Results<Item: Decodable>: Decodable {
        let success: Bool
        let data: [Item]
    }

    private struct Grid: Decodable, Sendable {
        fileprivate let url: URL
        fileprivate let thumb: URL?
    }

    private let baseURL = URL(string: "https://www.steamgriddb.com/api/v2")!
    private let session = URLSession(configuration: CatalogNetwork.ephemeral(), delegate: NoRedirects(), delegateQueue: nil)

    public init() {}

    public func findGames(_ title: String, key: String) async throws -> [ArtworkGame] {
        let url = baseURL.appending(path: "search/autocomplete").appending(component: title)
        return try await results(Game.self, from: url, key: key).map(\.artworkGame)
    }

    private func grid(for gameID: Int, key: String) async throws -> Grid? {
        let url = baseURL.appending(path: "grids/game/\(gameID)").appending(queryItems: [
            URLQueryItem(name: "dimensions", value: "512x512,1024x1024"),
            URLQueryItem(name: "mimes", value: "image/png,image/jpeg"),
            URLQueryItem(name: "types", value: "static"),
            URLQueryItem(name: "nsfw", value: "false"),
            URLQueryItem(name: "humor", value: "false"),
            URLQueryItem(name: "epilepsy", value: "false"),
            URLQueryItem(name: "limit", value: "1")
        ])
        return try await results(Grid.self, from: url, key: key).first
    }

    public func preview(for game: ArtworkGame, key: String) async throws -> ArtworkPreview? {
        guard let gameID = Int(game.id), let grid = try await grid(for: gameID, key: key) else { return nil }
        if let thumb = grid.thumb,
           let data = try? await imageData(from: thumb, limit: 512 * 1024),
           let jpeg = try? Self.thumbnail(from: data, maxSize: 112, fullSize: false) {
            return ArtworkPreview(reference: grid.url, jpeg: jpeg)
        }
        try Task.checkCancellation()
        guard let data = try await imageData(from: grid.url, limit: 8 * 1024 * 1024) else { return nil }
        return ArtworkPreview(reference: grid.url, jpeg: try Self.thumbnail(from: data, maxSize: 112))
    }

    public func artwork(for game: ArtworkGame, reference: URL?, key: String) async throws -> Data? {
        let url: URL
        if let reference {
            url = reference
        } else {
            guard let gameID = Int(game.id), let grid = try await grid(for: gameID, key: key) else { return nil }
            url = grid.url
        }
        guard let data = try await imageData(from: url, limit: 8 * 1024 * 1024) else { return nil }
        return try Self.thumbnail(from: data, maxSize: 512)
    }

    private func imageData(from image: URL, limit: Int) async throws -> Data? {
        guard image.scheme == "https", ["cdn.steamgriddb.com", "cdn2.steamgriddb.com"].contains(image.host ?? ""),
              image.user == nil, image.password == nil, image.port == nil || image.port == 443 else {
            throw ArtworkError.invalidImage
        }
        return try await receive(URLRequest(url: image), limit: limit)
    }

    private func results<Item: Decodable>(_ item: Item.Type, from url: URL, key: String) async throws -> [Item] {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        guard let data = try await receive(request, limit: 512 * 1024) else { return [] }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let payload = try decoder.decode(Results<Item>.self, from: data)
        guard payload.success else { throw ArtworkError.unavailable }
        return payload.data
    }

    private func receive(_ request: URLRequest, limit: Int) async throws -> Data? {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw ArtworkError.unavailable }
        if http.statusCode == 404 { return nil }
        if http.statusCode == 401 || http.statusCode == 403 { throw ArtworkError.unauthorized }
        guard http.statusCode == 200, http.expectedContentLength <= limit else {
            throw ArtworkError.unavailable
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw ArtworkError.unavailable }
            data.append(byte)
        }
        return data
    }

    private static func thumbnail(from data: Data, maxSize: Int, fullSize: Bool = true) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let size = properties[kCGImagePropertyPixelWidth] as? Int,
              fullSize ? [512, 1024].contains(size) : (1...1024).contains(size),
              properties[kCGImagePropertyPixelHeight] as? Int == size,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxSize
              ] as CFDictionary) else { throw ArtworkError.invalidImage }

        let result = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw ArtworkError.invalidImage }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ArtworkError.invalidImage }
        return result as Data
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}
