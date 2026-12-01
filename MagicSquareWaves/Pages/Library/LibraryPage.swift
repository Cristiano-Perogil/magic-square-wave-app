import PlayerDomain
import SwiftUI
import UniformTypeIdentifiers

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
                    LibraryGrid {
                        ForEach(library.games) { game in
                            NavigationLink(value: game.id) { gameCard(game) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("album-\(game.id)")
                        }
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
            .navigationDestination(for: String.self) { id in
                if let game = library.games.first(where: { $0.id == id }) {
                    AlbumPage(model: model, library: library, game: game) { pendingRemoval = $0 }
                }
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [
                UTType(importedAs: "dev.magic-square-waves.spc", conformingTo: .data),
                UTType(importedAs: "dev.magic-square-waves.ast", conformingTo: .data),
                .zip,
            ],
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
            let existing = Set(games.map(\.id))
            if navigation.libraryPath.contains(where: { !existing.contains($0) }) {
                navigation.libraryPath.removeAll()
            }
        }
    }

    private func gameCard(_ game: LibraryGame) -> some View {
        LibraryGridCard(title: game.name, subtitle: "\(game.platform) · \(TrackCountLabel.text(game.tracks.count))") {
            AlbumCover(url: model.artwork.artworkURL(forAlbumID: game.id))
        }
    }
}
