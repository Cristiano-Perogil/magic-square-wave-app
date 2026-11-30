import Foundation
import Observation
import PlayerStorage
import PlayerDomain

public typealias CatalogTitleResolver = @Sendable (CatalogGame, TrackTitleInput) async throws -> [String: String]

/// The app consumes catalog data and transfer state without working with the provider's HTML or URLs.
@MainActor
@Observable
public final class CatalogClient {
    private let library: any CatalogLibrary
    private let source: any CatalogProvider
    private let transfer: any CatalogArchiveTransfer
    private let titleNormalizationPlatforms: Set<CatalogConsole>
    private let titleResolver: CatalogTitleResolver?
    private let normalizationFailed: @MainActor (String) -> Void
    private let didImport: @MainActor () async -> Void
    private var states: [String: CatalogDownloadState] = [:]
    private var installed: [String: [String]] = [:]
    @ObservationIgnored private var installedRevision = -1
    @ObservationIgnored private var pendingResume: (id: String, archive: URL, data: Data)?
    @ObservationIgnored private var activeToken: UUID?

    public var sourceName: String { source.name }
    public var sourceURL: URL { source.homeURL }
    public let consoles: [CatalogConsole]
    public let configurationError: String?
    public private(set) var transferGame: CatalogGame?
    public var activeDownload: CatalogGame? {
        guard let transferGame, state(for: transferGame).isActive else { return nil }
        return transferGame
    }

    public convenience init(
        library: any CatalogLibrary, provider: any CatalogProvider,
        titleNormalizationPlatforms: Set<CatalogConsole> = [], titleResolver: CatalogTitleResolver? = nil,
        normalizationFailed: @escaping @MainActor (String) -> Void = { _ in },
        didImport: @escaping @MainActor () async -> Void = {}
    ) {
        self.init(library: library, provider: provider, transfer: CatalogTransfer(),
                  titleNormalizationPlatforms: titleNormalizationPlatforms, titleResolver: titleResolver,
                  normalizationFailed: normalizationFailed, didImport: didImport)
    }

    init(
        library: any CatalogLibrary, provider: any CatalogProvider, transfer: any CatalogArchiveTransfer,
        titleNormalizationPlatforms: Set<CatalogConsole> = [], titleResolver: CatalogTitleResolver? = nil,
        normalizationFailed: @escaping @MainActor (String) -> Void = { _ in },
        didImport: @escaping @MainActor () async -> Void = {}
    ) {
        self.library = library
        source = provider
        self.transfer = transfer
        self.titleNormalizationPlatforms = titleNormalizationPlatforms
        self.titleResolver = titleResolver
        self.normalizationFailed = normalizationFailed
        self.didImport = didImport
        do {
            consoles = try CatalogConfiguration.load().filter { provider.supportedConsoles.contains($0) }
            configurationError = nil
        } catch {
            consoles = []
            configurationError = error.localizedDescription
        }
    }

    public func page(console: CatalogConsole, query: String, number: Int) async throws -> CatalogPage {
        guard consoles.contains(console), number > 0 else { throw CatalogError.invalidConfiguration }
        return try await source.page(console: console, query: query, number: number, enabled: consoles)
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
        do {
            applyLibraryStatus(try await library.catalogStatus())
        } catch {
            // Library access is retried on the next visit. An import reports its own error.
        }
    }

    func applyLibraryStatus(_ snapshot: CatalogLibraryStatus) {
        guard snapshot.revision >= installedRevision else { return }
        installedRevision = snapshot.revision
        installed = snapshot.albums
    }

    public func state(for game: CatalogGame) -> CatalogDownloadState {
        if let state = states[game.id], state.isActive { return state }
        if let issues = installed[game.libraryKey] {
            if game.console == .wii, Self.containsLegacyASTIssue(issues), let state = states[game.id] { return state }
            return .available(issues: issues)
        }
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

    public func canStart(_ album: CatalogAlbum) -> Bool {
        guard activeDownload == nil, consoles.contains(album.game.console), album.canDownload else { return false }
        return switch state(for: album.game) {
        case .ready, .interrupted: true
        case let .available(issues): album.game.console == .wii && Self.containsLegacyASTIssue(issues)
        case .downloading, .importing, .normalizingTitles: false
        }
    }

    private static func containsLegacyASTIssue(_ issues: [String]) -> Bool {
        // Older library records stored the skipped AST entry only as a diagnostic string.
        let suffix = " — formato ainda indisponível."
        return issues.contains { issue in
            issue.hasSuffix(suffix) && issue.dropLast(suffix.count).lowercased().hasSuffix(".ast")
        }
    }

    private func begin(_ album: CatalogAlbum, resumeData: Data?) {
        let game = album.game
        guard canStart(album), let archive = album.archive else { return }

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
        let game = album.game
        var report: ImportReport?
        do {
            let file = try await transfer.download(
                archive, destination: source.archiveDestination,
                limit: type(of: library).archiveByteLimit(profile: game.console.archiveProfile),
                resumeData: resumeData, resourceTimeout: game.console.transferTimeout
            ) { [weak self] bytes, expected in
                Task { @MainActor in self?.updateProgress(id: game.id, token: token, bytes: bytes, expected: expected) }
            }
            defer { try? FileManager.default.removeItem(at: file) }
            states[game.id] = .importing
            report = try await library.importCatalogArchive(file, id: game.libraryKey, title: game.title, metadata: AlbumMetadata(
                title: game.title, releaseDate: album.releaseDate ?? game.year,
                manufacturer: album.publisher ?? game.developer, platform: game.console.name,
                alternativeTitle: game.alternativeTitle
            ), profile: game.console.archiveProfile, normalize: titleNormalization(for: album, token: token))
            applyLibraryStatus(try await library.catalogStatus())
            states.removeValue(forKey: game.id)
        } catch let interruption as DownloadInterruption {
            if let data = interruption.resumeData {
                pendingResume = (game.id, archive, data)
            }
            states[game.id] = .interrupted(
                message: interruption.underlying.localizedDescription, canResume: interruption.resumeData != nil,
                issues: installed[game.libraryKey] ?? []
            )
        } catch CatalogError.http(let status) {
            states[game.id] = .interrupted(
                message: "\(sourceName) respondeu com erro HTTP \(status).", canResume: false,
                issues: installed[game.libraryKey] ?? []
            )
        } catch ImportError.noTracks(let issues) {
            states[game.id] = .interrupted(
                message: ImportError.noTracks([]).localizedDescription, canResume: false, issues: issues
            )
        } catch {
            states[game.id] = .interrupted(
                message: error.localizedDescription, canResume: false, issues: installed[game.libraryKey] ?? []
            )
        }
        activeToken = nil
        if let report {
            await didImport()
            if report.titleNormalizationFailed { normalizationFailed(game.title) }
        }
    }

    private func titleNormalization(for album: CatalogAlbum, token: UUID) -> NormalizeTrackTitles? {
        guard titleNormalizationPlatforms.contains(album.game.console), let titleResolver else { return nil }
        return { [weak self] input in
            await self?.beginTitleNormalization(game: album.game, token: token)
            return try await titleResolver(album.game, input)
        }
    }

    private func beginTitleNormalization(game: CatalogGame, token: UUID) {
        guard activeToken == token else { return }
        states[game.id] = .normalizingTitles
    }

    private func updateProgress(id: String, token: UUID, bytes: Int64, expected: Int64?) {
        guard token == activeToken,
              case let .downloading(previous, _) = states[id], bytes >= previous else { return }
        states[id] = .downloading(bytes: bytes, expected: expected)
    }
}
