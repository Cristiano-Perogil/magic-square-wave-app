import Foundation
import PlayerDomain
import PlayerStorage

/// Adapts a source to the app's catalog, independently of its API or page layout.
public protocol CatalogProvider: Sendable {
    var name: String { get }
    var homeURL: URL { get }
    var supportedConsoles: Set<CatalogConsole> { get }
    /// Verified resource folder to stable library key, shared by equivalent editions across providers.
    var bundledCollectionKeys: [String: String] { get }
    var archiveDestination: CatalogDestination { get }
    func page(console: CatalogConsole?, query: String, number: Int, enabled: [CatalogConsole]) async throws -> CatalogPage
    func album(for game: CatalogGame) async throws -> CatalogAlbum
}

public extension CatalogProvider {
    var bundledCollectionKeys: [String: String] { [:] }
}

public protocol CatalogLibrary: Sendable {
    static func archiveByteLimit(profile: ArchiveProfile) throws -> Int
    func catalogStatus() async throws -> CatalogLibraryStatus
    func importCatalogArchive(
        _ url: URL, id: String, title: String, metadata: AlbumMetadata?, profile: ArchiveProfile?,
        normalize: NormalizeTrackTitles?
    ) async throws -> ImportReport
}

extension LibraryStore: CatalogLibrary {}

protocol CatalogArchiveTransfer: Sendable {
    func download(
        _ url: URL, destination: CatalogDestination, limit: Int, resumeData: Data?, resourceTimeout: TimeInterval,
        onProgress: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws -> URL
}
