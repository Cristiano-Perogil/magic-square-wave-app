import PlayerCatalog
import PlayerDomain
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: PlayerViewModel
    let catalog: CatalogClient
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @AccessibilityFocusState private var focusMiniPlayer: Bool
    @State private var showingImporter = false
    @State private var showingPlayer = false
    @State private var pendingRemoval: [Track] = []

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
                placeholder("Configurações", icon: "gearshape", description: "Ainda não há opções disponíveis.")
            }
        }
        .tabViewBottomAccessory {
            if let track = model.selection {
                miniPlayer(track)
            }
        }
        .tint(.mint)
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [UTType(importedAs: "dev.magic-square-waves.spc", conformingTo: .data), .zip],
            allowsMultipleSelection: true
        ) { result in
            Task { await model.importFiles(result) }
        }
        .sheet(isPresented: $showingPlayer, onDismiss: { focusMiniPlayer = true }) {
            if let track = model.selection {
                NowPlayingView(model: model, track: track)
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
        .confirmationDialog("Remover da biblioteca?", isPresented: Binding(
            get: { !pendingRemoval.isEmpty },
            set: { if !$0 { pendingRemoval = [] } }
        ), titleVisibility: .visible) {
            Button("Remover", role: .destructive) {
                let tracks = pendingRemoval
                pendingRemoval = []
                Task {
                    await model.remove(tracks)
                    await catalog.refreshLibraryStatus()
                }
            }
            Button("Cancelar", role: .cancel) { pendingRemoval = [] }
        } message: {
            Text("As faixas selecionadas serão removidas do dispositivo.")
        }
        .task {
            await model.load()
            await catalog.refreshLibraryStatus()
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
    }

    private var library: some View {
        NavigationStack {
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
                            columns: [GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 142), spacing: 16)],
                            alignment: .leading,
                            spacing: 24
                        ) {
                            ForEach(model.games) { game in
                                NavigationLink(value: game.id) { gameCard(game) }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("game-\(game.id)")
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
            ConsoleCover()
                .aspectRatio(1, contentMode: .fit)
            Text(game.name)
                .font(.headline)
                .multilineTextAlignment(.leading)
            Text(game.tracks.count == 1 ? "1 faixa" : "\(game.tracks.count) faixas")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func gameDetail(_ game: PlayerViewModel.Game) -> some View {
        List {
            Section {
                VStack(spacing: 12) {
                    ConsoleCover().aspectRatio(1, contentMode: .fit).frame(maxWidth: 240)
                    Text(game.name).font(.title2.bold()).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                    Text(([game.metadata?.releaseDate, game.metadata?.manufacturer, game.metadata?.platform].compactMap { $0 }).isEmpty
                         ? (game.tracks.first?.sourceName.lowercased().hasSuffix(".spc") == true ? "Super Nintendo" : "NES / Famicom")
                         : [game.metadata?.releaseDate, game.metadata?.manufacturer, game.metadata?.platform].compactMap { $0 }.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical)
                Button {
                    Task { await model.setShuffle(true, tracks: game.tracks) }
                } label: {
                    Label("Reproduzir aleatoriamente", systemImage: "shuffle")
                }
                Button("Remover álbum", systemImage: "trash", role: .destructive) {
                    pendingRemoval = game.tracks
                }
            }
            ForEach(collections(for: game), id: \.name) { collection in
                Section {
                    ForEach(collection.tracks) { track in
                        Button {
                            Task { await model.play(track) }
                        } label: {
                            HStack(spacing: 14) {
                                let selected = model.selection == track
                                Image(systemName: selected && model.isPlaying ? "waveform" : "music.note")
                                    .frame(width: 24)
                                    .foregroundStyle(.mint)
                                    .accessibilityHidden(true)
                                Text(track.title)
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 0)
                            }
                        }
                        .swipeActions {
                            Button("Remover", systemImage: "trash", role: .destructive) {
                                pendingRemoval = [track]
                            }
                        }
                        .accessibilityIdentifier("track-\(track.sourceName)")
                        .accessibilityValue(model.selection == track && model.isPlaying ? "Reproduzindo" : "")
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func collections(for game: PlayerViewModel.Game) -> [(name: String?, tracks: [Track])] {
        Dictionary(grouping: game.tracks, by: \.collection).map { ($0.key, $0.value) }
            .sorted { ($0.name ?? "").localizedStandardCompare($1.name ?? "") == .orderedAscending }
    }

    private func miniPlayer(_ track: Track) -> some View {
        HStack(spacing: 5) {
            Button {
                showingPlayer = true
            } label: {
                HStack(spacing: 10) {
                    ConsoleCover().frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title).font(.subheadline.weight(.semibold))
                        if !typeSize.isAccessibilitySize {
                            Text(track.game).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Agora reproduzindo, \(track.title), \(track.game)")
            .accessibilityIdentifier("open-now-playing")
            .accessibilityFocused($focusMiniPlayer)

            PlaybackButton(model: model)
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
