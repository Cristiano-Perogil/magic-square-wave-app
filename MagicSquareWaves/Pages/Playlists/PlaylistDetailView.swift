import SwiftUI
import PlayerDomain

struct PlaylistDetailView: View {
    let playlist: SavedPlaylist
    let player: PlayerViewModel
    let edit: () -> Void
    let remove: () -> Void

    var body: some View {
        let tracks = player.playlistTracks(playlist)
        let isCurrent = player.playingPlaylistID == playlist.id
        let shuffling = isCurrent && player.shuffleEnabled
        return List {
            Section {
                VStack(spacing: 12) {
                    CollectionHeader(title: playlist.title, subtitle: TrackCountLabel.text(tracks.count)) {
                        PlaylistCover(data: playlist.artwork)
                    }
                    ShuffleButton(isActive: shuffling, isPlaying: player.isPlaying, didFinish: player.didFinishPlayback) {
                        Task { await player.togglePlaylistShuffle(playlist) }
                    }
                    .disabled(tracks.isEmpty || player.isChangingPlayback)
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
                        .foregroundStyle(AppColor.secondaryText)
                }
            }
        }
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Editar playlist", systemImage: "pencil") { edit() }
                    RemovalMenuButton(title: "Remover playlist", action: remove)
                        .disabled(player.isChangingPlayback)
                } label: {
                    Label("Opções da playlist", systemImage: "ellipsis").labelStyle(.iconOnly)
                }
                .accessibilityIdentifier("playlist-options")
            }
        }
    }
}
