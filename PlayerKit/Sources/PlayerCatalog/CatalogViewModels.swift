import Foundation
import Observation

@MainActor
protocol CatalogServing {
    var configurationError: String? { get }
    var activeDownload: CatalogGame? { get }
    func page(console: CatalogConsole, query: String, number: Int) async throws -> CatalogPage
    func search(query: String, number: Int) async throws -> CatalogPage
    func album(for game: CatalogGame) async throws -> CatalogAlbum
    func state(for game: CatalogGame) -> CatalogDownloadState
    func availability(for game: CatalogGame) -> CatalogAlbumAvailability
    func canStart(_ album: CatalogAlbum) -> Bool
    func download(_ album: CatalogAlbum)
    func resume(_ album: CatalogAlbum)
}

extension CatalogClient: CatalogServing {}

@MainActor
@Observable
public final class CatalogBrowseModel {
    public struct Request: Equatable {
        fileprivate let query: String
        fileprivate let number: Int
        fileprivate let generation: Int
    }

    public enum State {
        case consoles
        case loading(isSearch: Bool)
        case results(CatalogPage)
        case failure(String, canRetry: Bool)
    }

    private let catalog: any CatalogServing
    private let searchDelay: Duration
    public let console: CatalogConsole?
    public var search = "" {
        didSet {
            if query != oldValue.trimmingCharacters(in: .whitespacesAndNewlines) {
                number = 1
                generation += 1
            }
        }
    }
    private var number = 1
    private var generation = 0
    private var response: (Request, State)?

    public convenience init(catalog: CatalogClient, console: CatalogConsole?) {
        self.init(service: catalog, console: console, searchDelay: .milliseconds(300))
    }

    init(service: any CatalogServing, console: CatalogConsole?, searchDelay: Duration) {
        catalog = service
        self.console = console
        self.searchDelay = searchDelay
    }

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var request: Request { Request(query: query, number: number, generation: generation) }

    public var state: State {
        if let error = catalog.configurationError { return .failure(error, canRetry: false) }
        if console == nil, query.isEmpty { return .consoles }
        if let (loaded, state) = response, loaded == request { return state }
        return .loading(isSearch: !query.isEmpty)
    }

    public func previousPage() {
        guard case let .results(page) = state, page.number > 1 else { return }
        number = page.number - 1
        generation += 1
    }

    public func nextPage() {
        guard case let .results(page) = state, page.hasNext else { return }
        number = page.number + 1
        generation += 1
    }

    public func retryLoading() { generation += 1 }

    public func load(_ request: Request) async {
        guard request == self.request, catalog.configurationError == nil,
              console != nil || !request.query.isEmpty, response?.0 != request else { return }
        do {
            if !request.query.isEmpty { try await Task.sleep(for: searchDelay) }
            let page: CatalogPage
            if let console {
                page = try await catalog.page(console: console, query: request.query, number: request.number)
            } else {
                page = try await catalog.search(query: request.query, number: request.number)
            }
            guard !Task.isCancelled, request == self.request else { return }
            response = (request, .results(page))
        } catch {
            guard !Task.isCancelled, request == self.request else { return }
            response = (request, .failure(error.localizedDescription, canRetry: true))
        }
    }
}

@MainActor
@Observable
public final class CatalogAlbumModel {
    public enum Content {
        case loading
        case loaded(CatalogAlbum)
        case failure(String)
    }

    private let catalog: any CatalogServing
    public let game: CatalogGame
    public private(set) var content = Content.loading
    public private(set) var request = 0
    @ObservationIgnored private var completedRequest: Int?
    @ObservationIgnored private var loading: Task<Void, Never>?

    public convenience init(catalog: CatalogClient, game: CatalogGame) {
        self.init(service: catalog, game: game)
    }

    init(service: any CatalogServing, game: CatalogGame) {
        catalog = service
        self.game = game
    }

    public var album: CatalogAlbum? {
        if case let .loaded(album) = content { return album }
        return nil
    }

    public var downloadState: CatalogDownloadState { catalog.state(for: game) }

    public var canStartDownload: Bool { album.map { catalog.canStart($0) } ?? false }

    public var libraryAvailability: CatalogAlbumAvailability { catalog.availability(for: game) }

    public var needsRestoration: Bool { libraryAvailability == .needsRestoration }

    public var restorationError: String? {
        guard needsRestoration, case let .interrupted(message, _, _) = downloadState else { return nil }
        return message
    }

    public var downloadExplanation: String? {
        if !game.console.canImport { return "Reprodução de \(game.console.format) ainda indisponível." }
        if let album, !album.canDownload { return "Pacote original indisponível." }
        if let active = catalog.activeDownload, active.id != game.id { return "Baixando \(active.title)." }
        return nil
    }

    public var downloadHint: String {
        if case .interrupted(_, canResume: true, _) = downloadState {
            return "Retoma o download interrompido."
        }
        if case .available = downloadState { return "Baixa as faixas que ganharam suporte." }
        return "Baixa o álbum e adiciona as faixas à biblioteca."
    }

    public func startDownload() {
        guard let album, catalog.canStart(album) else { return }
        if case .interrupted(_, canResume: true, _) = downloadState {
            catalog.resume(album)
        } else {
            catalog.download(album)
        }
    }

    public func retryLoading() {
        guard case .failure = content else { return }
        content = .loading
        request += 1
    }

    public func cancelLoading() { loading?.cancel() }

    public func load(_ request: Int) async {
        guard request == self.request, request != completedRequest else { return }
        if let loading {
            await loading.value
            return
        }
        // The open navigation route owns this task, including while a different tab is visible.
        let task = Task { [weak self, catalog, game] in
            let result: Content
            do {
                result = .loaded(try await catalog.album(for: game))
            } catch {
                result = .failure(error.localizedDescription)
            }
            guard let self else { return }
            loading = nil
            guard !Task.isCancelled, request == self.request else { return }
            content = result
            completedRequest = request
        }
        loading = task
        await task.value
    }
}
