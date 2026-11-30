import SwiftUI
import PlayerDomain

struct PlaylistsView: View {
    let player: PlayerViewModel
    let acceptRelationship: (String, String, String) async throws -> Void
    let generator: PlaylistGenerator
    @State private var library = PlaylistLibraryModel()
    @State private var path: [UUID] = []
    @State private var editing: SavedPlaylist?
    @State private var removal: SavedPlaylist?
    @State private var error: String?

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if library.isLoading {
                    LoadingIndicator("Carregando playlists")
                } else if let error = library.error {
                    ContentUnavailableView {
                        Label("Playlists indisponíveis", systemImage: "exclamationmark.circle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Tentar novamente") { Task { await library.load() } }
                    }
                } else if library.playlists.isEmpty {
                    ContentUnavailableView("Nenhuma playlist", systemImage: "music.note.list",
                                           description: Text("Toque em Adicionar para criar uma playlist."))
                } else {
                    LibraryGrid {
                        ForEach(library.playlists) { playlist in
                            NavigationLink(value: playlist.id) {
                                LibraryGridCard(title: playlist.title, subtitle: TrackCountLabel.text(playlist.entries.count)) {
                                    PlaylistCover(data: playlist.artwork)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("playlist-card")
                        }
                    }
                }
            }
            .navigationTitle("Playlists")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Adicionar playlist", systemImage: "plus") { editing = SavedPlaylist() }
                        .accessibilityIdentifier("add-playlist")
                        .disabled(library.isLoading || library.error != nil)
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let playlist = library.playlists.first(where: { $0.id == id }) {
                    PlaylistDetailView(playlist: playlist, player: player, edit: { editing = playlist },
                                       remove: { removal = playlist })
                }
            }
        }
        .task { await library.load() }
        .fullScreenCover(item: $editing) { playlist in
            NavigationStack {
                PlaylistEditor(playlist: playlist, player: player, generator: generator, acceptRelationship: acceptRelationship) { updated in
                    try await library.save(updated)
                    await player.updatePlaylist(updated)
                }
            }
            .tint(AppColor.accent)
        }
        .alert("Remover playlist?", isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }
        ), presenting: removal) { playlist in
            Button("Remover", role: .destructive) { Task { await remove(playlist) } }
            Button("Cancelar", role: .cancel) {}
        } message: { playlist in
            Text("A playlist “\(playlist.title)” será removida da sua coleção.")
        }
        .alert("Não foi possível remover a playlist", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {} message: {
            Text(error ?? "")
        }
    }

    private func remove(_ playlist: SavedPlaylist) async {
        do {
            try await library.remove(playlist)
            await player.stopPlaylist(playlist.id)
            path.removeAll { $0 == playlist.id }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
