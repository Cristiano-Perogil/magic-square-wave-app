import Foundation
import Observation
import PlayerStorage
import PlayerDomain

/// The app consumes catalog data and transfer state without working with the provider's HTML or URLs.
@MainActor
@Observable
public final class CatalogClient {
    private let library: LibraryStore
    private let source = ZopharSource()
    private let transfer = CatalogTransfer()
    private var states: [String: CatalogDownloadState] = [:]
    private var installed: [String: [String]] = [:]
    @ObservationIgnored private var pendingResume: (id: String, archive: URL, data: Data)?
    @ObservationIgnored private var activeToken: UUID?

    public let sourceName = "Zophar’s Domain"
    public let sourceURL = ZopharSource.site.appending(path: "music")
    public let consoles: [CatalogConsole]
    public let configurationError: String?
    public private(set) var transferGame: CatalogGame?
    public var activeDownload: CatalogGame? {
        guard let transferGame, state(for: transferGame).isActive else { return nil }
        return transferGame
    }
    public private(set) var libraryRevision = 0

    public init(library: LibraryStore) {
        self.library = library
        do {
            consoles = try CatalogConfiguration.load()
            configurationError = nil
        } catch {
            consoles = []
            configurationError = error.localizedDescription
        }
    }

    public func page(console: CatalogConsole, query: String, number: Int) async throws -> CatalogPage {
        guard consoles.contains(console), number > 0 else { throw CatalogError.invalidConfiguration }
        return try await source.page(console: console, query: query, number: number)
    }

    public func search(query: String, number: Int) async throws -> CatalogPage {
        guard !query.isEmpty, number > 0 else { throw CatalogError.invalidConfiguration }
        return try await source.page(console: nil, query: query, number: number, enabled: consoles)
    }

    public func album(for game: CatalogGame) async throws -> CatalogAlbum {
        guard consoles.contains(game.console) else { throw CatalogError.invalidConfiguration }
        return try await source.album(for: game)
    }

    public func refreshLibraryStatus() async {
        let revision = libraryRevision
        do {
            let linked = try await library.linkCatalogAlbum(
                "zophar:/music/nintendo-snes-spc/super-mario-world", toLocalCollection: "Super Mario World (EMU)"
            )
            let albums = try await library.catalogAlbums()
            if revision == libraryRevision { installed = albums }
            if linked { libraryRevision += 1 }
        } catch {
            // Library access is retried on the next visit. An import reports its own error.
        }
    }

    public func state(for game: CatalogGame) -> CatalogDownloadState {
        if let issues = installed[game.id] { return .available(issues: issues) }
        return states[game.id] ?? .ready
    }

    public func download(_ album: CatalogAlbum) {
        begin(album, resumeData: nil)
    }

    public func resume(_ album: CatalogAlbum) {
        let data = pendingResume.flatMap { pending in
            pending.id == album.game.id && pending.archive == album.archive ? pending.data : nil
        }
        begin(album, resumeData: data)
    }

    private func begin(_ album: CatalogAlbum, resumeData: Data?) {
        let game = album.game
        guard activeDownload == nil, consoles.contains(game.console), album.canDownload,
              let archive = album.archive, installed[game.id] == nil else { return }

        // Keep at most one interrupted transfer and no on-disk catalog cache.
        states.removeAll()
        pendingResume = nil
        transferGame = game
        states[game.id] = .downloading(bytes: 0, expected: nil)
        let token = UUID()
        activeToken = token
        Task { await run(album, archive: archive, resumeData: resumeData, token: token) }
    }

    private func run(_ album: CatalogAlbum, archive: URL, resumeData: Data?, token: UUID) async {
        defer { activeToken = nil }
        let game = album.game
        do {
            let file = try await transfer.download(
                archive, limit: LibraryStore.archiveByteLimit(), resumeData: resumeData
            ) { [weak self] bytes, expected in
                Task { @MainActor in self?.updateProgress(id: game.id, token: token, bytes: bytes, expected: expected) }
            }
            defer { try? FileManager.default.removeItem(at: file) }
            states[game.id] = .importing
            let report = try await library.importCatalogArchive(file, id: game.id, title: game.title, metadata: AlbumMetadata(
                title: game.title, releaseDate: album.releaseDate ?? game.year,
                manufacturer: album.publisher ?? game.developer, platform: game.console.name,
                alternativeTitle: game.alternativeTitle
            ))
            installed[game.id] = report.issues
            states.removeValue(forKey: game.id)
            libraryRevision += 1
        } catch let interruption as DownloadInterruption {
            if let data = interruption.resumeData {
                pendingResume = (game.id, archive, data)
            }
            states[game.id] = .interrupted(
                message: interruption.underlying.localizedDescription, canResume: interruption.resumeData != nil
            )
        } catch {
            states[game.id] = .interrupted(message: error.localizedDescription, canResume: false)
        }
    }

    private func updateProgress(id: String, token: UUID, bytes: Int64, expected: Int64?) {
        guard token == activeToken,
              case let .downloading(previous, _) = states[id], bytes >= previous else { return }
        states[id] = .downloading(bytes: bytes, expected: expected)
    }
}
