import PlayerCatalog
import SwiftUI

struct ContentView: View {
    let playlists: PlaylistLibraryModel
    let model: PlayerViewModel
    let library: LibraryViewModel
    let generator: PlaylistGenerator
    let catalog: CatalogClient
    @Environment(\.scenePhase) private var scenePhase
    @AccessibilityFocusState private var focusMiniPlayer: Bool
    @State private var showingPlayer = false
    @State private var pendingTrackDestination: AppNavigation.TrackDestination?
    @State private var navigation = AppNavigation()

    var body: some View {
        @Bindable var artwork = library.artwork
        @Bindable var notices = library.notices
        @Bindable var navigation = navigation
        TabView(selection: $navigation.selection) {
            Tab("Biblioteca", systemImage: "square.grid.2x2", value: .library) {
                LibraryPage(model: model, library: library, navigation: navigation)
            }
            Tab("Playlists", systemImage: "music.note.list", value: .playlists) {
                PlaylistsView(library: playlists, player: model, acceptRelationship: library.acceptRelationship, generator: generator)
            }
            Tab("Catálogo", systemImage: "magnifyingglass", value: .catalog) {
                CatalogView(catalog: catalog, library: library, navigation: navigation)
            }
            Tab("Configurações", systemImage: "gearshape", value: .settings) {
                SettingsView(model: model, artwork: library.artwork)
            }
        }
        .modifier(MiniPlayerAccessory(isEnabled: model.playerTrack != nil) {
            if let track = model.playerTrack {
                MiniPlayer(model: model, track: track, focus: $focusMiniPlayer) { showingPlayer = true }
            }
        })
        .tint(AppColor.accent)
        .sheet(isPresented: $showingPlayer, onDismiss: {
            if let destination = pendingTrackDestination {
                pendingTrackDestination = nil
                if let album = library.games.first(where: { $0.id == destination.albumID }),
                   album.tracks.contains(where: { $0.id == destination.trackID }) {
                    navigation.openTrack(albumID: destination.albumID, trackID: destination.trackID)
                } else {
                    focusMiniPlayer = model.playerTrack != nil
                }
            } else {
                focusMiniPlayer = model.playerTrack != nil
            }
        }) {
            if let track = model.playerTrack {
                NowPlayingView(model: model, track: track) { albumID, trackID in
                    pendingTrackDestination = .init(albumID: albumID, trackID: trackID)
                    showingPlayer = false
                }
            }
        }
        .sheet(item: $artwork.artworkChoice) { choice in
            NavigationStack {
                List(choice.games) { game in
                    ArtworkSuggestionRow(game: game, model: artwork) { reference in
                        artwork.artworkChoice = nil
                        Task { await artwork.chooseArtwork(game, reference: reference, for: choice.album) }
                    }
                }
                .navigationTitle("Selecionar jogo")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar") { artwork.artworkChoice = nil }
                    }
                }
            }
        }
        .sheet(item: $notices.current) { notice in
            NavigationStack {
                List {
                    Text(notice.message)
                }
                .navigationTitle(notice.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("OK") { notices.current = nil }
                    }
                }
            }
        }
        .alert(notices.alert?.title ?? "", isPresented: Binding(
            get: { notices.alert != nil },
            set: { if !$0 { notices.alert = nil } }
        ), presenting: notices.alert) { _ in
            Button("OK", role: .cancel) { notices.alert = nil }
        } message: { notice in
            Text(notice.message)
        }
        .task(id: model.isPlaying) {
            guard model.isPlaying else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                await model.updateElapsed()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .inactive {
                Task { await model.setInForeground(phase == .active) }
            }
        }
        .onChange(of: model.playerTrack) { _, track in
            if track == nil { showingPlayer = false }
        }
    }
}
