import PlayerDomain
import SwiftUI

struct AlbumPage: View {
    let model: PlayerViewModel
    let library: LibraryViewModel
    let game: LibraryGame
    let navigation: AppNavigation
    @AccessibilityFocusState(for: .voiceOver) private var focusedTrackID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibleTrackIDs: Set<String> = []
    @State private var scrollCompletedID: UUID?
    let remove: (LibraryViewModel.Removal) -> Void

    var body: some View {
        let metadata = [game.metadata?.releaseDate, game.metadata?.manufacturer, game.metadata?.platform]
            .compactMap { $0 }
        let platform = game.platform
        let isShuffling = model.isShuffling(game)
        let isNormalizing = library.normalizingAlbums.contains(game.id)

        return ScrollViewReader { proxy in
            List {
                Section {
                    VStack(spacing: 12) {
                        CollectionHeader(title: game.name, subtitle: metadata.isEmpty ? platform : metadata.joined(separator: " · ")) {
                            AlbumCover(url: library.artwork.artworkURL(forAlbumID: game.id))
                        }
                        ShuffleButton(isActive: isShuffling, isPlaying: model.isPlaying,
                                      didFinish: model.didFinishPlayback, isAvailable: !game.tracks.isEmpty) {
                            Task { await model.toggleAlbumShuffle(game) }
                        }
                        .accessibilityIdentifier("album-shuffle-transport")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
                    .listRowSeparator(.hidden)
                }
                Section {
                    ForEach(Array(game.tracks.enumerated()), id: \.element.id) { index, track in
                        AlbumTrackRow(track: track, number: index + 1, albumID: game.id, model: model,
                                      playbackStatus: playbackStatus, remove: remove)
                            .id(track.id)
                            .accessibilityFocused($focusedTrackID, equals: track.id)
                            .onAppear {
                                visibleTrackIDs.insert(track.id)
                                focusDestinationIfReady()
                            }
                            .onDisappear { visibleTrackIDs.remove(track.id) }
                    }
                }
            }
            .task(id: navigation.trackDestination?.id) {
                guard let destination = navigation.trackDestination, destination.albumID == game.id else { return }
                guard game.tracks.contains(where: { $0.id == destination.trackID }) else {
                    navigation.trackDestination = nil
                    return
                }
                scrollCompletedID = nil
                await Task.yield()
                guard !Task.isCancelled, navigation.trackDestination?.id == destination.id else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35), completionCriteria: .logicallyComplete) {
                    proxy.scrollTo(destination.trackID, anchor: .center)
                } completion: {
                    guard navigation.trackDestination?.id == destination.id else { return }
                    scrollCompletedID = destination.id
                    focusDestinationIfReady()
                }
            }
            .onChange(of: game.tracks) { _, tracks in
                if let destination = navigation.trackDestination, destination.albumID == game.id,
                   !tracks.contains(where: { $0.id == destination.trackID }) {
                    navigation.trackDestination = nil
                }
            }
            .onDisappear {
                if navigation.trackDestination?.albumID == game.id { navigation.trackDestination = nil }
            }
            .listStyle(.plain)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if library.artwork.canFindArtwork(for: game.id) {
                            let searching = library.artwork.isLookingUpArtwork(forAlbumID: game.id)
                            Button(searching ? "Buscando capa…" : "Buscar capa", systemImage: "photo") {
                                Task { await library.artwork.findArtwork(forAlbumID: game.id) }
                            }
                            .disabled(searching)
                        }
                        Button("Normalizar nomes das faixas", systemImage: "text.badge.checkmark") {
                            Task { await library.normalizeTitles(for: game) }
                        }
                        .disabled(isNormalizing)
                        RemovalMenuButton(title: "Remover álbum") {
                            remove(.init(albumID: game.id, trackID: nil))
                        }
                    } label: {
                        if isNormalizing {
                            LoadingIndicator("Normalizando nomes das faixas", showsLabel: false)
                        } else {
                            Label("Opções do álbum", systemImage: "ellipsis")
                                .labelStyle(.iconOnly)
                        }
                    }
                    .accessibilityIdentifier("album-options")
                }
            }
        }
    }

    private func focusDestinationIfReady() {
        guard let destination = navigation.trackDestination, destination.albumID == game.id,
              scrollCompletedID == destination.id, visibleTrackIDs.contains(destination.trackID) else { return }
        focusedTrackID = destination.trackID
        navigation.trackDestination = nil
    }

    private var playbackStatus: LocalizedStringKey {
        if model.didFinishPlayback { return "Concluída" }
        return model.isPlaying ? "Reproduzindo" : "Pausada"
    }
}
