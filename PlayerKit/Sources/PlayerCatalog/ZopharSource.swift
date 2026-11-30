import Foundation
import libxml2

public struct ZopharSource: CatalogProvider {
    static let site = URL(string: "https://www.zophar.net")!
    public let name = "Zophar’s Domain"
    public var homeURL: URL { Self.site.appending(path: "music") }
    public let supportedConsoles = Set(CatalogConsole.allCases)
    public var archiveDestination: CatalogDestination { Self.archives }
    static let pages = CatalogDestination(host: "www.zophar.net", pathPrefix: "/music/")
    static let archives = CatalogDestination(host: "fi.zophar.net", pathPrefix: "/soundfiles/", fileExtension: "zip")

    public init() {}

    private static let maxHTMLBytes = 2 * 1_024 * 1_024
    private let session = URLSession(
        configuration: CatalogNetwork.ephemeral(),
        delegate: CatalogRedirects(destination: Self.pages),
        delegateQueue: nil
    )

    public func page(console: CatalogConsole?, query: String, number: Int, enabled: [CatalogConsole] = CatalogConsole.allCases) async throws -> CatalogPage {
        let path = query.isEmpty ? "/music/" + (console?.sourcePath ?? "") : "/music/search"
        var address = URLComponents(url: Self.site, resolvingAgainstBaseURL: false)!
        address.path = path
        var items: [URLQueryItem] = [.init(name: "page", value: String(number))]
        if !query.isEmpty {
            items.append(.init(name: "search", value: String(query.prefix(100))))
            if let console { items.append(.init(name: "search_consoleid", value: console.searchID)) }
        }
        address.queryItems = items
        guard let url = address.url else { throw CatalogError.invalidAddress }
        return try Self.parsePage(await html(at: url), console: console, number: number, enabled: enabled)
    }

    public func album(for game: CatalogGame) async throws -> CatalogAlbum {
        try Self.parseAlbum(await html(at: game.sourceURL), game: game)
    }

    private func html(at url: URL) async throws -> Data {
        guard Self.pages.contains(url) else { throw CatalogError.invalidAddress }
        let (stream, response) = try await session.bytes(from: url)
        do {
            try CatalogNetwork.validate(response, destination: Self.pages)
        } catch CatalogError.http(let status) {
            throw ZopharHTTPError(status: status)
        }
        guard response.expectedContentLength <= Self.maxHTMLBytes,
              response.mimeType == "text/html" else { throw CatalogError.invalidPage }

        var data = Data()
        if response.expectedContentLength > 0 {
            data.reserveCapacity(Int(response.expectedContentLength))
        }
        for try await byte in stream {
            guard data.count < Self.maxHTMLBytes else {
                stream.task.cancel()
                throw CatalogError.invalidPage
            }
            data.append(byte)
        }
        return data
    }

    static func parsePage(_ data: Data, console: CatalogConsole?, number: Int, enabled: [CatalogConsole] = CatalogConsole.allCases) throws -> CatalogPage {
        let document = try HTMLDocument(data)
        let table = "//table[@id='gamelist']"
        let rows = document.nodes(table + "//tr[td[@class='name']/a]")
        // Empty searches can omit the table entirely.
        if document.nodes(table).isEmpty {
            let message = document.text("//*[@id='gamelistpage']//p[@class='found_stats']")?.lowercased() ?? ""
            guard message.hasPrefix("found 0") || message.contains("no games") || message.contains("no results") else {
                throw CatalogError.invalidPage
            }
        }

        var seen: Set<String> = []
        let games = rows.compactMap { row -> CatalogGame? in
            let nameCell = "./td[@class='name']"
            guard let title = document.text(nameCell + "/a", in: row),
                  let href = document.text(nameCell + "/a/@href", in: row),
                  let url = URL(string: href, relativeTo: site)?.absoluteURL,
                  Self.pages.contains(url),
                  let matched = enabled.first(where: { candidate in
                      let prefix = "/music/" + candidate.sourcePath + "/"
                      return url.path.hasPrefix(prefix) && !url.path.dropFirst(prefix.count).isEmpty
                          && !url.path.dropFirst(prefix.count).contains("/")
                  }),
                  console == nil || console == matched,
                  seen.insert(url.path).inserted else { return nil }

            return CatalogGame(
                id: "zophar:" + url.path, title: title,
                alternativeTitle: document.text(nameCell + "/span[@class='alternative_names']", in: row),
                console: matched, year: document.text("./td[@class='year']", in: row),
                developer: document.text("./td[@class='developer']", in: row),
                sourceURL: url
            )
        }

        let next = document.text("(//li[@class='pagination-next']/a/@href)[1]")
            .flatMap { URLComponents(string: $0)?.queryItems }
            .flatMap { $0.first { $0.name == "page" }?.value }
            .flatMap(Int.init)
        return CatalogPage(games: games, number: number, hasNext: next == number + 1)
    }

    static func parseAlbum(_ data: Data, game: CatalogGame) throws -> CatalogAlbum {
        let document = try HTMLDocument(data)
        let info = "//*[@id='music_info']"
        guard let title = document.text(info + "/h2") else { throw CatalogError.invalidPage }
        func metadata(_ label: String) -> String? {
            document.text(info + "/p[span[@class='infoname' and normalize-space(.)='\(label):']]/span[@class='infodata']")
        }

        let archive = document.text(
            "//*[@id='mass_download']/a[contains(normalize-space(.),'Download original music files')]/@href"
        ).flatMap { URL(string: $0, relativeTo: game.sourceURL)?.absoluteURL }
         .flatMap { Self.archives.contains($0) ? $0 : nil }
        let tracks = document.nodes("//table[@id='tracklist']//tr[td[@class='name']]")
            .enumerated().compactMap { index, row -> CatalogTrack? in
                guard let name = document.text("./td[@class='name']", in: row) else { return nil }
                return CatalogTrack(
                    id: index, number: document.text("./td[@class='number']", in: row),
                    title: name, duration: document.text("./td[@class='length']", in: row)
                )
            }

        return CatalogAlbum(
            game: CatalogGame(
                id: game.id, title: title, alternativeTitle: metadata("Alternative name") ?? game.alternativeTitle,
                console: game.console, year: game.year, developer: metadata("Developer") ?? game.developer,
                sourceURL: game.sourceURL
            ),
            releaseDate: metadata("Release date"), publisher: metadata("Publisher"),
            rippedBy: metadata("Ripped by"), taggedBy: metadata("Tagged by"),
            tracks: tracks, archive: archive
        )
    }
}

extension CatalogConsole {
    var sourcePath: String {
        switch self {
        case .snes: "nintendo-snes-spc"
        case .nes: "nintendo-nes-nsf"
        case .megaDrive: "sega-mega-drive-genesis"
        case .masterSystem: "sega-master-system-vgm"
        case .nintendo64: "nintendo-64-usf"
        case .wii: "nintendo-wii"
        }
    }

    var searchID: String {
        switch self {
        case .snes: "2"
        case .nes: "1"
        case .megaDrive: "8"
        case .masterSystem: "7"
        case .nintendo64: "10"
        case .wii: "14"
        }
    }
}

private struct ZopharHTTPError: LocalizedError {
    let status: Int
    var errorDescription: String? { "O Zophar’s Domain respondeu com erro HTTP \(status)." }
}
