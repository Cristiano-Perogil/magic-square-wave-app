import PlayerCatalog
import PlayerDomain
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: PlayerViewModel
    let catalog: CatalogClient
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .subheadline) private var trackNumberWidth: CGFloat = 32
    @AccessibilityFocusState private var focusMiniPlayer: Bool
    @State private var showingImporter = false
    @State private var showingPlayer = false
    @State private var pendingRemoval: PlayerViewModel.Removal?
    @State private var libraryPath: [String] = []

    var body: some View {
        TabView {
            Tab("Biblioteca", systemImage: "square.grid.2x2") {
                library
            }
            Tab("Playlists", systemImage: "music.note.list") {
                placeholder("Playlists", icon: "music.note.list", description: "As playlists estarão disponíveis em uma próxima versão.")
            }
            Tab("Catálogo", systemImage: "magnifyingglass") {
                CatalogView(catalog: catalog)
            }
            Tab("Configurações", systemImage: "gearshape") {
                SettingsView(model: model)
            }
        }
        .modifier(MiniPlayerAccessory(isEnabled: model.playerTrack != nil) {
            if let track = model.playerTrack {
                miniPlayer(track)
            }
        })
        .tint(.mint)
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [
                UTType(importedAs: "dev.magic-square-waves.spc", conformingTo: .data),
                UTType(importedAs: "dev.magic-square-waves.ast", conformingTo: .data),
                .zip,
            ],
            allowsMultipleSelection: true
        ) { result in
            Task { await model.importFiles(result) }
        }
        .sheet(isPresented: $showingPlayer, onDismiss: {
            focusMiniPlayer = model.playerTrack != nil
        }) {
            if let track = model.playerTrack {
                NowPlayingView(model: model, track: track)
            }
        }
        .sheet(item: $model.artworkChoice) { choice in
            NavigationStack {
                List(choice.games) { game in
                    ArtworkSuggestionRow(game: game, model: model) { grid in
                        model.artworkChoice = nil
                        Task { await model.chooseArtwork(game, grid: grid, for: choice.album) }
                    }
                }
                .navigationTitle("Selecionar jogo")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar") { model.artworkChoice = nil }
                    }
                }
            }
        }
        .sheet(item: $model.notice) { notice in
            NavigationStack {
                List {
                    Text(notice.message)
                    ForEach(Array(notice.issues.enumerated()), id: \.offset) { _, issue in
                        Text(issue)
                    }
                }
                .navigationTitle(notice.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("OK") { model.notice = nil }
                    }
                }
            }
        }
        .alert("Remover da biblioteca?", isPresented: Binding(
            get: { pendingRemoval != nil },
            set: { if !$0 { pendingRemoval = nil } }
        ), presenting: pendingRemoval) { removal in
            Button("Remover", role: .destructive) {
                pendingRemoval = nil
                Task {
                    await model.remove(removal)
                    await catalog.refreshLibraryStatus()
                }
            }
            Button("Cancelar", role: .cancel) { pendingRemoval = nil }
        } message: { _ in
            Text("A remoção será aplicada ao álbum selecionado.")
        }
        .task {
            await model.load(prepareCatalog: catalog.refreshLibraryStatus)
        }
        .task(id: catalog.libraryRevision) {
            if catalog.libraryRevision > 0 { await model.refreshFromCatalog() }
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
        .onChange(of: model.games) { _, games in
            let existing = Set(games.map(\.id))
            if libraryPath.contains(where: { !existing.contains($0) }) {
                libraryPath.removeAll()
            }
        }
    }

    private var library: some View {
        NavigationStack(path: $libraryPath) {
            Group {
                if model.isLoading {
                    ProgressView("Carregando biblioteca")
                } else if model.games.isEmpty {
                    ContentUnavailableView {
                        Label("Biblioteca vazia", systemImage: "music.note")
                    } description: {
                        Text("Importe um SPC ou um álbum ZIP pelo app Arquivos.")
                    } actions: {
                        Button("Importar arquivos") { showingImporter = true }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.isImporting)
                    }
                } else {
                    ScrollView {
                        LazyVGrid(
                            columns: [
                                GridItem(
                                    typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 142),
                                    spacing: 16,
                                    alignment: .topLeading
                                )
                            ],
                            alignment: .leading,
                            spacing: 24
                        ) {
                            ForEach(model.games) { game in
                                NavigationLink(value: game.id) { gameCard(game) }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("album-\(game.id)")
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle("Biblioteca")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    if model.isImporting {
                        ProgressView()
                            .accessibilityLabel("Importando arquivos")
                    } else {
                        Button("Importar", systemImage: "plus") { showingImporter = true }
                            .accessibilityIdentifier("import-tracks")
                    }
                }
            }
            .navigationDestination(for: String.self) { id in
                if let game = model.games.first(where: { $0.id == id }) {
                    gameDetail(game)
                }
            }
        }
    }

    private func gameCard(_ game: PlayerViewModel.Game) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            AlbumCover(url: model.artworkURL(forAlbumID: game.id))
                .aspectRatio(1, contentMode: .fit)
            ZStack(alignment: .topLeading) {
                gameCardText(game, reservesSpace: true)
                    .hidden()
                    .accessibilityHidden(true)
                gameCardText(game, reservesSpace: false)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private func gameCardText(_ game: PlayerViewModel.Game, reservesSpace: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(game.name)
                .font(.headline)
                .lineLimit(2, reservesSpace: reservesSpace)
            Text("\(game.platform) · \(game.tracks.count == 1 ? "1 faixa" : "\(game.tracks.count) faixas")")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: reservesSpace)
        }
    }

    private func gameDetail(_ game: PlayerViewModel.Game) -> some View {
        let metadata = [game.metadata?.releaseDate, game.metadata?.manufacturer, game.metadata?.platform]
            .compactMap { $0 }
        let platform = game.platform
        let isShuffling = model.isShuffling(game)
        let canPauseShuffle = isShuffling && model.isPlaying
        let shuffleAction: LocalizedStringKey = if canPauseShuffle {
            "Pausar reprodução aleatória"
        } else if isShuffling, model.didFinishPlayback {
            "Reiniciar reprodução aleatória"
        } else if isShuffling {
            "Retomar reprodução aleatória"
        } else {
            "Reproduzir aleatoriamente"
        }

        return List {
            Section {
                VStack(spacing: 12) {
                    AlbumCover(url: model.artworkURL(forAlbumID: game.id))
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 240)
                    Text(game.name)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(metadata.isEmpty ? platform : metadata.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical)
                HStack {
                    Spacer(minLength: 0)
                    Button {
                        Task { await model.toggleAlbumShuffle(game) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: canPauseShuffle ? "pause.fill" : "play.fill")
                                .frame(width: 20)
                            Image(systemName: "shuffle")
                        }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.mint)
                    .accessibilityLabel(shuffleAction)
                    .accessibilityValue(isShuffling ? playbackStatus : "")
                    .accessibilityIdentifier("album-shuffle-transport")
                    Spacer(minLength: 0)
                }
                .listRowSeparator(.hidden)
            }
            Section {
                ForEach(Array(game.tracks.enumerated()), id: \.element.id) { index, track in
                    albumTrackRow(track, number: index + 1, albumID: game.id)
                }
            }
        }
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if model.hasArtworkKey, model.artworkURL(forAlbumID: game.id) == nil,
                       game.name != "Sem jogo identificado" {
                        let searching = model.isLookingUpArtwork(forAlbumID: game.id)
                        Button(searching ? "Buscando capa…" : "Buscar capa", systemImage: "photo") {
                            Task { await model.findArtwork(forAlbumID: game.id) }
                        }
                        .disabled(searching)
                    }
                    Button(role: .destructive) {
                        pendingRemoval = .init(albumID: game.id, trackID: nil)
                    } label: {
                        Label {
                            Text("Remover álbum")
                        } icon: {
                            if let icon = UIImage(systemName: "trash") {
                                Image(uiImage: icon.withTintColor(.systemRed, renderingMode: .alwaysOriginal))
                                    .renderingMode(.original)
                            }
                        }
                    }
                } label: {
                    Label("Opções do álbum", systemImage: "ellipsis")
                        .labelStyle(.iconOnly)
                }
                .accessibilityIdentifier("album-options")
            }
        }
    }

    private func albumTrackRow(_ track: Track, number: Int, albumID: String) -> some View {
        let isCurrent = model.playingAlbumID == albumID && model.playerTrack?.id == track.id
        let numberWidth = trackNumberWidth
        return Button {
            Task { await model.play(track, in: albumID) }
        } label: {
            HStack(spacing: 12) {
                Group {
                    if isCurrent {
                        Image(systemName: "waveform")
                            .foregroundStyle(.mint)
                    } else {
                        Text(number, format: .number)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
                .frame(width: numberWidth, alignment: .trailing)
                .accessibilityHidden(true)
                Text(track.title)
                    .foregroundStyle(isCurrent ? Color.mint : Color.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .swipeActions {
            Button("Remover", systemImage: "trash", role: .destructive) {
                pendingRemoval = .init(albumID: albumID, trackID: track.id)
            }
        }
        .accessibilityLabel("Faixa \(number), \(track.title)")
        .accessibilityValue(isCurrent ? playbackStatus : "")
        .accessibilityIdentifier("track-\(track.sourceName)")
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + numberWidth + 12 }
    }

    private var playbackStatus: LocalizedStringKey {
        if model.didFinishPlayback { return "Concluída" }
        return model.isPlaying ? "Reproduzindo" : "Pausada"
    }

    private func miniPlayer(_ track: Track) -> some View {
        HStack(spacing: 5) {
            Button {
                showingPlayer = true
            } label: {
                HStack(spacing: 10) {
                    AlbumCover(url: model.currentArtworkURL, cornerRadius: 6)
                        .frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.mint)
                        if !typeSize.isAccessibilitySize {
                            Text(model.currentAlbumTitle).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Agora reproduzindo, \(track.title), \(model.currentAlbumTitle)")
            .accessibilityIdentifier("open-now-playing")
            .accessibilityFocused($focusMiniPlayer)

            PlaybackButton(model: model)
            TrackNavigationButton(model: model, direction: .next)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    private func placeholder(_ title: String, icon: String, description: String) -> some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: icon, description: Text(description))
                .navigationTitle(title)
        }
    }
}

private struct MiniPlayerAccessory<Accessory: View>: ViewModifier {
    let isEnabled: Bool
    @ViewBuilder let accessory: () -> Accessory

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isEnabled, content: accessory)
        } else {
            content.tabViewBottomAccessory {
                if isEnabled { accessory() }
            }
        }
    }
}

private struct ArtworkSuggestionRow: View {
    let game: SteamGridDB.Game
    let model: PlayerViewModel
    let select: (SteamGridDB.Grid?) -> Void
    @State private var preview: SteamGridDB.Preview?

    var body: some View {
        Button {
            select(preview?.grid)
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let preview, let image = UIImage(data: preview.jpeg) {
                        Image(uiImage: image).resizable().scaledToFit()
                    } else {
                        ConsoleCover()
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 8))
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(game.name).foregroundStyle(.primary)
                    if let year = game.year {
                        Text(String(year)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .task(id: game.id) {
            preview = await model.artworkPreview(for: game)
        }
    }
}
