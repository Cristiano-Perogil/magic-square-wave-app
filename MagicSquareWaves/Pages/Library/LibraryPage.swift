import PlayerDomain
import SwiftUI

struct LibraryPage: View {
    let model: PlayerViewModel
    let library: LibraryViewModel
    @Bindable var navigation: AppNavigation
    @State private var showingImporter = false
    @State private var pendingRemoval: LibraryViewModel.Removal?

    var body: some View {
        NavigationStack(path: $navigation.libraryPath) {
            Group {
                if library.isLoading {
                    LoadingIndicator("Carregando biblioteca")
                } else if library.games.isEmpty {
                    ContentUnavailableView {
                        Label("Biblioteca vazia", systemImage: "music.note")
                    } description: {
                        Text("Importe um SPC ou um álbum ZIP pelo app Arquivos.")
                    } actions: {
                        Button("Importar arquivos") { showingImporter = true }
                            .buttonStyle(PrimaryActionButtonStyle())
                            .disabled(library.isImporting)
                    }
                } else {
                    LibraryAlbumGrid(albums: library.games, artwork: library.artwork) {
                        ShortcutBar(items: library.consoleShortcuts.map { console in
                            ShortcutItem(id: console.id, label: console.name, icon: console.icon) {
                                navigation.openConsole(console)
                            }
                        })
                        Text("Álbuns")
                            .font(AppFont.collectionTitle)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .navigationTitle("Biblioteca")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    if library.isImporting {
                        LoadingIndicator("Importando arquivos", showsLabel: false)
                    } else {
                        Button("Importar", systemImage: "plus") { showingImporter = true }
                            .accessibilityIdentifier("import-tracks")
                    }
                }
            }
            .navigationDestination(for: AppNavigation.LibraryRoute.self) { route in
                switch route {
                case let .console(console):
                    LibraryConsolePage(console: console, library: library)
                case let .album(id):
                    if let game = library.games.first(where: { $0.id == id }) {
                        AlbumPage(model: model, library: library, game: game) { pendingRemoval = $0 }
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: LibraryImportTypes.supported,
            allowsMultipleSelection: true
        ) { result in
            Task { await library.importFiles(result) }
        }
        .alert("Remover da biblioteca?", isPresented: Binding(
            get: { pendingRemoval != nil },
            set: { if !$0 { pendingRemoval = nil } }
        ), presenting: pendingRemoval) { removal in
            Button("Remover", role: .destructive) {
                pendingRemoval = nil
                Task {
                    await model.performLibraryRemoval { await library.remove(removal) }
                }
            }
            Button("Cancelar", role: .cancel) { pendingRemoval = nil }
        } message: { removal in
            Text(removal.trackID == nil
                 ? "O álbum, seus arquivos e as associações de faixas criadas para playlists serão removidos."
                 : "A faixa será removida do álbum selecionado.")
        }
        .onChange(of: library.games) { _, games in
            navigation.reconcileLibraryAlbums(Set(games.map(\.id)))
        }
    }
}

private struct LibraryConsolePage: View {
    let console: ConsolePresentation
    let library: LibraryViewModel

    var body: some View {
        let albums = library.albums(for: console)
        LibraryAlbumGrid(albums: albums, artwork: library.artwork) {
            AlbumCountLabel(count: albums.count)
                .accessibilityIdentifier("console-album-count")
        }
        .navigationTitle(console.name)
    }
}

private struct LibraryAlbumGrid<Header: View>: View {
    let albums: [LibraryGame]
    let artwork: LibraryArtworkModel
    @ViewBuilder let header: () -> Header

    var body: some View {
        LibraryGrid(header: header) {
            ForEach(albums) { game in
                NavigationLink(value: AppNavigation.LibraryRoute.album(game.id)) {
                    LibraryGridCard(title: game.name,
                                    subtitle: "\(game.platform) · \(TrackCountLabel.text(game.tracks.count))") {
                        AlbumCover(url: artwork.artworkURL(forAlbumID: game.id), cornerRadius: CollectionCardStyle.coverRadius)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("album-\(game.id)")
            }
        }
    }
}
