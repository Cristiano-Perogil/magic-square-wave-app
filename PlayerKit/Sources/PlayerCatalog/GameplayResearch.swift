import Foundation

public struct GameplayPage: Sendable {
    public let url: URL
    public let observations: [String]

    public init(url: URL, observations: [String]) {
        self.url = url
        self.observations = observations
    }
}

public protocol GameplayResearching: Sendable {
    func pages(for title: String, platform: String) async throws -> [GameplayPage]
}

/// Searches public indexes by installed game title. Only recognized guide and publisher hosts supply evidence.
public struct GameplayResearch: GameplayResearching {
    private static let guideHosts: Set<String> = [
        "strategywiki.org", "en.wikipedia.org", "gamefaqs.gamespot.com", "www.ign.com",
        "speeddemosarchive.com", "tasvideos.org", "www.nintendo.com", "www.konami.com",
        "en.enkeisha.com", "www.khinsider.com",
    ]

    public init() {}

    public func pages(for title: String, platform: String) async throws -> [GameplayPage] {
        async let open = webLinks(query: "\"\(title)\" \(platform) gameplay walkthrough")
        async let guides = guideLinks(for: title, host: "strategywiki.org", endpoint: "/w/api.php")
        async let articles = guideLinks(for: title, host: "en.wikipedia.org", endpoint: "/w/api.php")
        async let detailed = webLinks(query: "\"\(title)\" walkthrough stages planets music")
        let candidates = await (open, guides, articles, detailed)
        try Task.checkCancellation()
        var unique = Set<URL>()
        let slug = title.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let archive = slug.isEmpty ? nil : Self.url(host: "speeddemosarchive.com", path: "/" + slug + ".html", items: [])
        let discovered = (candidates.0 + candidates.3 + candidates.1).sorted { rank($0) > rank($1) }
        let links = ([archive].compactMap { $0 } + Array(discovered.prefix(10)) + candidates.2.prefix(1))
            .filter { unique.insert($0).inserted }
        return await withTaskGroup(of: (Int, GameplayPage?).self) { group in
            for (index, link) in links.prefix(12).enumerated() {
                group.addTask { (index, try? await page(link, title: title)) }
            }
            var results: [(Int, GameplayPage)] = []
            for await (index, page) in group {
                if let page { results.append((index, page)) }
            }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private func webLinks(query: String) async -> [URL] {
        let host = "html.duckduckgo.com"
        guard let url = Self.url(host: host, path: "/html/", items: [.init(name: "q", value: query)]),
              let data = try? await fetch(url, allowedHosts: [host]),
              let document = try? HTMLDocument(data) else { return [] }
        return document.nodes("//a[contains(concat(' ', normalize-space(@class), ' '), ' result__a ')]").compactMap {
            guard let address = document.text("./@href", in: $0),
                  let url = URL(string: address, relativeTo: url)?.absoluteURL else { return nil }
            if Self.permitted(url, hosts: Self.guideHosts) { return url }
            guard ["duckduckgo.com", host].contains(url.host ?? ""),
                  let redirect = URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems?
                    .first(where: { $0.name == "uddg" })?.value,
                  let target = URL(string: redirect), Self.permitted(target, hosts: Self.guideHosts) else { return nil }
            return target
        }
    }

    private func guideLinks(for title: String, host: String, endpoint: String) async -> [URL] {
        let items = [
            URLQueryItem(name: "action", value: "opensearch"),
            URLQueryItem(name: "search", value: title),
            URLQueryItem(name: "limit", value: "10"),
        ]
        guard let url = Self.url(host: host, path: endpoint, items: items),
              let data = try? await fetch(url, allowedHosts: [host]),
              let result = try? JSONSerialization.jsonObject(with: data) as? [Any],
              result.count == 4, let labels = result[1] as? [String], let links = result[3] as? [String] else { return [] }
        let name = Self.normalized(title)
        return zip(labels, links).compactMap { label, link in
            let candidate = Self.normalized(label)
            guard candidate == name || candidate.hasPrefix(name + " "),
                  let url = URL(string: link), Self.permitted(url, hosts: [host]) else { return nil }
            return url
        }.sorted { rank($0) > rank($1) }
    }

    private func rank(_ url: URL) -> Int {
        let path = url.path.lowercased()
        if path.contains("walkthrough") || path.contains("table_of_contents") || path.contains("/faqs/") { return 2 }
        if path.contains("controls") || path.contains("/videos") { return 0 }
        return 1
    }

    private func page(_ url: URL, title: String) async throws -> GameplayPage? {
        let data = try await fetch(url, allowedHosts: Self.guideHosts)
        let document = try HTMLDocument(data)
        let heading = document.text("//title") ?? document.text("//h1") ?? ""
        let name = Self.normalized(title)
        guard (" " + Self.normalized(heading) + " ").contains(" " + name + " ") else { return nil }
        let content = "//*[@id='mw-content-text'] | //article | //main"
        let selector = ".//h2 | .//h3 | .//h4 | .//p | .//li | .//tr | .//td"
        let nodes = document.nodes(content).first.map { document.nodes(selector, in: $0) }
            ?? document.nodes("//body//h2 | //body//h3 | //body//h4 | //body//p | //body//li | //body//tr")
        let outline = nodes.prefix(600).compactMap { document.text(".", in: $0) }
        let preformatted = document.nodes("//pre").prefix(4).flatMap { document.lines(in: $0, limit: 1_200) }
        let observations = outline + preformatted
        return observations.isEmpty ? nil : GameplayPage(url: url, observations: observations)
    }

    private func fetch(_ url: URL, allowedHosts: Set<String>) async throws -> Data {
        guard Self.permitted(url, hosts: allowedHosts) else { throw CatalogError.invalidAddress }
        let configuration = CatalogNetwork.ephemeral(resourceTimeout: 12)
        configuration.timeoutIntervalForRequest = 8
        let session = URLSession(configuration: configuration, delegate: GameplayRedirects(hosts: allowedHosts),
                                 delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        request.setValue("MagicSquareWaves/1.0 (gameplay research)", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, let final = http.url, (200..<300).contains(http.statusCode),
              Self.permitted(final, hosts: allowedHosts),
              http.expectedContentLength <= 1_048_576,
              ["text/html", "application/json"].contains(http.mimeType ?? "") else {
            throw CatalogError.invalidPage
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1_048_576 else { throw CatalogError.sizeLimit }
            data.append(byte)
        }
        return data
    }

    private static func url(host: String, path: String, items: [URLQueryItem]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        if !items.isEmpty { components.queryItems = items }
        return components.url
    }

    fileprivate static func permitted(_ url: URL, hosts: Set<String>) -> Bool {
        url.scheme == "https" && (url.port == nil || url.port == 443) && url.user == nil && url.password == nil
            && hosts.contains(url.host ?? "")
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}

private final class GameplayRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    private let hosts: Set<String>

    init(hosts: Set<String>) { self.hosts = hosts }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let url = request.url, GameplayResearch.permitted(url, hosts: hosts) else { return nil }
        return request
    }
}
