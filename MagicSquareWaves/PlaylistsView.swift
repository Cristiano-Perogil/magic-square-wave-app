import PlayerCatalog
import PlayerDomain
import SwiftUI

struct PlaylistsView: View {
    let player: PlayerViewModel
    let catalog: CatalogClient
    @State private var library = PlaylistLibraryModel()
    @State private var path: [UUID] = []
    @State private var editing: SavedPlaylist?
    @State private var removal: SavedPlaylist?
    @State private var error: String?

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if library.isLoading {
                    ProgressView("Carregando playlists")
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
                                LibraryGridCard(title: playlist.title, subtitle: Self.trackCount(playlist.entries.count)) {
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
                    detail(playlist)
                }
            }
        }
        .task { await library.load() }
        .fullScreenCover(item: $editing) { playlist in
            NavigationStack {
                PlaylistEditor(playlist: playlist, player: player, catalog: catalog) { updated in
                    try await library.save(updated)
                    await player.updatePlaylist(updated)
                }
            }
            .tint(.mint)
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

    private func detail(_ playlist: SavedPlaylist) -> some View {
        let tracks = player.playlistTracks(playlist)
        let isCurrent = player.playingPlaylistID == playlist.id
        let shuffling = isCurrent && player.shuffleEnabled
        let playing = shuffling && player.isPlaying
        return List {
            Section {
                VStack(spacing: 12) {
                    PlaylistCover(data: playlist.artwork)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 240)
                    Text(playlist.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(Self.trackCount(tracks.count)).foregroundStyle(.secondary)
                    Button {
                        Task { await player.togglePlaylistShuffle(playlist) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: playing ? "pause.fill" : "play.fill").frame(width: 20)
                            Image(systemName: "shuffle")
                        }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.mint)
                    .disabled(tracks.isEmpty || player.isChangingPlayback)
                    .accessibilityLabel(playing ? "Pausar reprodução aleatória" :
                        shuffling ? (player.didFinishPlayback ? "Reiniciar reprodução aleatória" : "Retomar reprodução aleatória") :
                        "Reproduzir aleatoriamente")
                    .accessibilityIdentifier("play-playlist")
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical)
                .listRowSeparator(.hidden)
            }
            Section {
                ForEach(tracks) { item in
                    let current = isCurrent && item.id == player.playingEntryID
                    Button {
                        Task { await player.play(playlist, entryID: item.id) }
                    } label: {
                        PlaylistTrackLabel(item: item, player: player, isCurrent: current)
                    }
                    .accessibilityValue(current ? (player.isPlaying ? "Reproduzindo" : "Selecionada no player") : "")
                    .accessibilityIdentifier("playlist-track")
                }
                if tracks.count < playlist.entries.count {
                    Label("\(playlist.entries.count - tracks.count) ocorrências indisponíveis", systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Editar playlist", systemImage: "pencil") { editing = playlist }
                    Button(role: .destructive) {
                        removal = playlist
                    } label: {
                        Label {
                            Text("Remover playlist")
                        } icon: {
                            if let icon = UIImage(systemName: "trash") {
                                Image(uiImage: icon.withTintColor(.systemRed, renderingMode: .alwaysOriginal))
                                    .renderingMode(.original)
                            }
                        }
                    }
                    .disabled(player.isChangingPlayback)
                } label: {
                    Label("Opções da playlist", systemImage: "ellipsis").labelStyle(.iconOnly)
                }
                .accessibilityIdentifier("playlist-options")
            }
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

    static func trackCount(_ count: Int) -> String { count == 1 ? "1 faixa" : "\(count) faixas" }
}

struct PlaylistCover: View {
    let data: Data?

    var body: some View {
        Color.mint.opacity(0.13)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let data, let image = UIImage(data: data) {
                    GeometryReader { proxy in
                        Image(uiImage: image)
                            .resizable().scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                } else {
                    Image(systemName: "music.note.list").font(.largeTitle).foregroundStyle(.mint)
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

struct PlaylistTrackLabel: View {
    let item: PlayerViewModel.PlaylistTrack
    let player: PlayerViewModel
    var isCurrent = false

    var body: some View {
        HStack(spacing: 12) {
            AlbumCover(url: player.artworkURL(forAlbumID: item.albumID), cornerRadius: 6)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.track.title).foregroundStyle(isCurrent ? Color.mint : Color.primary)
                Text(item.track.game).font(.subheadline).foregroundStyle(.secondary)
            }
            if isCurrent {
                Spacer(minLength: 4)
                Image(systemName: "waveform").foregroundStyle(.mint).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
