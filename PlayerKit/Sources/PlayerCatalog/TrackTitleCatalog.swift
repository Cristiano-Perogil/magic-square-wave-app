import Foundation
import PlayerDomain
import TrackMetadata

public struct TrackTitleCatalog: Sendable {
    private enum Kind: String, Decodable {
        case streamTable, filenameList, numberedSPCTable

        var format: PlayableFormat {
            switch self {
            case .streamTable: .ast
            case .filenameList: .brstm
            case .numberedSPCTable: .spc
            }
        }
    }

    private struct Entry: Decodable {
        let title: String
        let platform: String
        let year: String
        let url: URL
        let kind: Kind
        let section: String?
    }

    private enum SourceError: Error {
        case unavailable, invalidResponse
    }

    private static let entries: [Entry] = {
        guard let url = Bundle.module.url(forResource: "TrackTitleSources", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }()

    public init() {}

    public func resolve(game: CatalogGame, input: TrackTitleInput) async throws -> [String: String] {
        try await resolve(game: game.title, platform: game.console.id, releaseDate: game.year, input: input)
    }

    public func resolveInstalledTitles(
        album: AlbumMetadata, input: TrackTitleInput
    ) async throws -> [String: String] {
        let formats = Set(input.tracks.map(\.format))
        let platforms = Set(formats.map(\.platformKey))
        let platform = formats.first { $0.platform == album.platform }?.platformKey
            ?? (platforms.count == 1 ? platforms.first : nil)
        return try await resolve(game: album.title, platform: platform, releaseDate: album.releaseDate, input: input)
    }

    private func resolve(
        game: String, platform: String?, releaseDate: String?, input: TrackTitleInput
    ) async throws -> [String: String] {
        let local = TrackTitleNormalizer.titles(for: input)
        guard let platform, let entry = Self.entry(game: game, platform: platform, releaseDate: releaseDate),
              input.tracks.contains(where: { $0.format == entry.kind.format && local[$0.id] == nil }) else {
            return local
        }
        do {
            let references = try await titles(from: entry)
            return TrackTitleNormalizer.titles(for: input, references: references)
        } catch {
            try Task.checkCancellation()
            if !local.isEmpty { return local }
            throw error
        }
    }

    private func titles(from entry: Entry) async throws -> [TrackTitleReference] {
        guard let host = entry.url.host else { throw SourceError.unavailable }
        let destination = CatalogDestination(host: host, pathPrefix: entry.url.path)
        let session = URLSession(configuration: CatalogNetwork.ephemeral(resourceTimeout: 12),
                                 delegate: CatalogRedirects(destination: destination), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let maxBytes = 2 * 1024 * 1024
        let (bytes, response) = try await session.bytes(from: entry.url)
        try CatalogNetwork.validate(response, destination: destination)
        guard response.expectedContentLength <= maxBytes else { throw SourceError.invalidResponse }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maxBytes else { throw SourceError.invalidResponse }
            data.append(byte)
        }
        switch entry.kind {
        case .streamTable:
            guard let section = entry.section else { throw SourceError.invalidResponse }
            return try Self.streamTable(data, section: section)
        case .filenameList:
            return try Self.filenameList(data, edition: entry.title)
        case .numberedSPCTable:
            return try Self.numberedSPCTable(data)
        }
    }

    private static func entry(game: String, platform: String, releaseDate: String?) -> Entry? {
        let key = editionKey(game)
        let matches = entries.filter { entry in
            entry.platform == platform && editionKey(entry.title) == key
                && (releaseDate.map { $0.contains(entry.year) } ?? true)
        }
        return matches.count == 1 ? matches.first : nil
    }

    static func streamTable(_ data: Data, section: String) throws -> [TrackTitleReference] {
        guard !section.isEmpty, section.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else {
            throw SourceError.invalidResponse
        }
        let document = try HTMLDocument(data)
        let path = "//table[preceding-sibling::h2[1]/span[@id='\(section)']]//tr"
        return document.nodes(path).compactMap { row in
            guard let title = document.text("./td[1]", in: row),
                  let filename = document.text("./td[7]", in: row),
                  filename.range(of: #"^[A-Za-z0-9_][A-Za-z0-9_.-]*$"#, options: .regularExpression) != nil else { return nil }
            let suffix = filename.lowercased().hasSuffix(".ast") ? "" : ".ast"
            return TrackTitleReference(filename: filename + suffix, title: title)
        }
    }

    static func numberedSPCTable(_ data: Data) throws -> [TrackTitleReference] {
        let document = try HTMLDocument(data)
        return document.nodes("//table[@class='tracklist']//tr[@class='track']").compactMap { row in
            guard let number = document.text("./td[@class='tracknumber']", in: row),
                  number.range(of: #"^[0-9]{1,3}[a-z]?$"#, options: .regularExpression) != nil,
                  let title = document.text("./td[@class='tracktitle']", in: row) else { return nil }
            return TrackTitleReference(filename: "\(number) \(title).spc", title: title)
        }
    }

    static func filenameList(_ data: Data, edition: String) throws -> [TrackTitleReference] {
        var lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)[...]
        guard let header = lines.popFirst(), editionKey(String(header)) == editionKey(edition) else {
            throw SourceError.invalidResponse
        }
        return lines.compactMap { line in
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            let filename = parts[0].trimmingCharacters(in: .whitespaces)
            guard filename.lowercased().hasSuffix(".brstm") else { return nil }
            return TrackTitleReference(filename: filename, title: parts[1].trimmingCharacters(in: .whitespaces))
        }
    }

    private static func editionKey(_ value: String) -> String {
        value.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}
