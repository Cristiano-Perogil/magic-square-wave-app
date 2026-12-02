import PlayerAudio
import PlayerCatalog
import PlayerStorage
import SwiftUI

@main
struct MagicSquareWavesApp: App {
    @State private var playlists: PlaylistLibraryModel
    @State private var player: PlayerViewModel
    @State private var library: LibraryViewModel
    @State private var catalog: CatalogClient
    private static let bundledCollection = "Super Mario World (EMU)"
    private let store: LibraryStore
    private let generator: PlaylistGenerator

    init() {
        let store = LibraryStore()
        let notices = AppNotices()
        let artwork = LibraryArtworkModel(
            library: store, provider: SteamGridDB(),
            credentials: ArtworkCredentials(service: "dev.magic-square-waves.steamgriddb")
        )
        let titleCatalog = TrackTitleCatalog()
        let library = LibraryViewModel(library: store, artwork: artwork, notices: notices,
                                       resolveTitles: titleCatalog.resolveInstalledTitles)
        let player = PlayerViewModel(library: library, audio: AudioPlayback(),
                                     preferences: PlaybackPreferences(defaults: .standard),
                                     mediaURL: { track in await store.mediaURL(for: track) })
        let catalog = CatalogClient(
            library: store, provider: ZopharSource(),
            titleNormalizationPlatforms: Set(CatalogConsole.allCases.filter(\.canImport)),
            titleResolver: titleCatalog.resolve,
            normalizationFailed: { [weak notices] title in notices?.showTitleNormalizationFailure(for: title) },
            didImport: { [weak library] in await library?.refresh() }
        )
        library.didRefresh = { [weak player] in await player?.reconcileLibrary() }
        library.didRemove = { [weak catalog] in await catalog?.refreshLibraryStatus() }
        artwork.notify = { [weak notices] title, message in notices?.show(title, message) }
        artwork.didUpdateArtwork = { [weak player] albumID in
            guard let player, player.playingAlbumID == albumID else { return }
            await player.refreshNowPlayingArtwork()
        }
        SystemMediaControls.connect(to: player)
        self.store = store
        self.generator = PlaylistGenerator(catalogAlbum: catalog.matchingAlbum, relationships: library.relationships,
                                           research: GameplayResearch(), recommender: FoundationCampaignRecommender())
        _playlists = State(initialValue: PlaylistLibraryModel(store: PlaylistStore(), didSave: player.updatePlaylist, didRemove: player.stopPlaylist))
        _player = State(initialValue: player)
        _library = State(initialValue: library)
        _catalog = State(initialValue: catalog)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(playlists: playlists, model: player, library: library, generator: generator, catalog: catalog)
                .preferredColorScheme(.dark)
                .task {
                    let tracks = await library.load(prepare: seedBundledCollection, synchronize: syncInitialCatalogStatus)
                    if let track = tracks?.first(where: { $0.sourceName == "11a Overworld.spc" }) {
                        player.prepareInitialSelection(track)
                    }
                }
        }
    }

    private func seedBundledCollection() async throws {
        let collection = Self.bundledCollection
        if let folder = Bundle.main.url(forResource: collection, withExtension: nil) {
            let files = try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            )
            if files.contains(where: { $0.pathExtension.lowercased() == "spc" }) {
                try await store.seedIfNeeded(from: folder)
            }
        }
    }

    private func syncInitialCatalogStatus() async {
        if let key = catalog.libraryKey(forBundledCollection: Self.bundledCollection) {
            _ = try? await store.linkCatalogAlbum(key, toLocalCollection: Self.bundledCollection)
        }
        await catalog.refreshLibraryStatus()
    }
}
