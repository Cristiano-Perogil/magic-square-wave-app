import ImageIO
import PhotosUI
import PlayerCatalog
import PlayerDomain
import SwiftUI
import UniformTypeIdentifiers

struct PlaylistEditor: View {
    let player: PlayerViewModel
    let catalog: CatalogClient
    let save: (SavedPlaylist) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft: SavedPlaylist
    @State private var photo: PhotosPickerItem?
    @State private var canGenerate = false
    @State private var showingAI = false
    @State private var isSaving = false
    @State private var isLoadingPhoto = false
    @State private var error: String?
    @State private var review: PlaylistReview?
    @State private var beforeGeneration: SavedPlaylist?
    @State private var ai = AIPlaylistModel()

    init(playlist: SavedPlaylist, player: PlayerViewModel, catalog: CatalogClient,
         save: @escaping (SavedPlaylist) async throws -> Void) {
        _draft = State(initialValue: playlist)
        self.player = player
        self.catalog = catalog
        self.save = save
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    PhotosPicker(selection: $photo, matching: .images) {
                        PlaylistCover(data: draft.artwork)
                            .frame(width: 72, height: 72)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "camera.fill").font(.caption)
                                    .padding(5).background(.regularMaterial, in: Circle())
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Escolher capa da galeria")
                    .disabled(isLoadingPhoto)
                    TextField("Título da playlist", text: $draft.title)
                        .accessibilityIdentifier("playlist-title")
                }
                if draft.artwork != nil {
                    Button("Remover capa", role: .destructive) { draft.artwork = nil }
                }
                if isLoadingPhoto { ProgressView("Carregando capa") }
            }
            Section {
                NavigationLink {
                    PlaylistPicker(player: player) { entries in draft.entries += entries }
                } label: {
                    Label("Adicionar músicas", systemImage: "plus.circle")
                }
                let rows = player.playlistTracks(draft)
                let byID = Dictionary(uniqueKeysWithValues: rows.compactMap { row in row.id.map { ($0, row) } })
                ForEach(draft.entries) { entry in
                    if let item = byID[entry.id] {
                        PlaylistTrackLabel(item: item, player: player)
                            .accessibilityIdentifier("playlist-edit-entry-\(entry.id)")
                    } else {
                        Label("Faixa indisponível", systemImage: "music.note").foregroundStyle(.secondary)
                    }
                }
                .onDelete { draft.entries.remove(atOffsets: $0) }
                .onMove { draft.entries.move(fromOffsets: $0, toOffset: $1) }
            }
            if let review {
                if !review.warnings.isEmpty {
                    Section("Avisos da geração") {
                        ForEach(review.warnings, id: \.self) { Text($0) }
                    }
                }
                if !review.sources.isEmpty {
                    Section("Fontes consultadas") {
                        ForEach(review.sources, id: \.self) { url in Link(url.host ?? "Abrir fonte", destination: url) }
                    }
                }
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancelar") {
                    if review != nil, let original = beforeGeneration {
                        draft = original
                        review = nil
                        showingAI = true
                    } else {
                        dismiss()
                    }
                }
                .disabled(isSaving)
            }
            ToolbarItemGroup(placement: .confirmationAction) {
                if draft.entries.count > 1 { EditButton().disabled(isSaving) }
                Button("Salvar") { Task { await saveDraft() } }
                    .disabled(isSaving || isLoadingPhoto || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("save-playlist")
            }
        }
        .safeAreaInset(edge: .bottom) {
                if canGenerate && review == nil {
                    Button {
                        beforeGeneration = draft
                        showingAI = true
                    } label: {
                        Label("Criar com IA", systemImage: "sparkles").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                    .controlSize(.large)
                    .padding(12)
                    .background(.bar)
                    .disabled(isSaving)
                    .accessibilityIdentifier("create-ai-playlist")
                }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { canGenerate = PlaylistGenerator.isAvailable }
        }
        .fullScreenCover(isPresented: $showingAI) {
            NavigationStack {
                AIPlaylistView(player: player, catalog: catalog, model: ai) { result in
                    draft.entries += result.entries
                    if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft.title = result.title }
                    review = result
                }
            }
            .tint(.mint)
        }
        .task(id: photo) { await loadPhoto(photo) }
        .alert("Playlist indisponível", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {} message: {
            Text(error ?? "")
        }
    }

    private func saveDraft() async {
        isSaving = true
        defer { isSaving = false }
        do {
            draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
            try await save(draft)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        isLoadingPhoto = true
        defer {
            if item == photo { isLoadingPhoto = false }
        }
        do {
            guard let image = try await item.loadTransferable(type: Data.self),
                  let jpeg = PlaylistArtwork.jpeg(from: image) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            guard !Task.isCancelled, item == photo else { return }
            draft.artwork = jpeg
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

private enum PlaylistArtwork {
    static func jpeg(from data: Data) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
            else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}

private struct PlaylistPicker: View {
    enum Filter: String, CaseIterable {
        case albums = "Álbuns", tracks = "Faixas", games = "Jogos"
    }

    let player: PlayerViewModel
    let add: ([PlaylistEntry]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var filter = Filter.albums
    @State private var search = ""
    @State private var entries: [PlaylistEntry] = []

    var body: some View {
        List {
            Section {
                Picker("Mostrar", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            switch filter {
            case .albums:
                ForEach(player.games.filter { matches($0.name) }) { album in
                    groupButton(album.name, icon: "square.stack", albums: [album])
                }
            case .games:
                let grouped = Dictionary(grouping: player.games) { album in
                    album.metadata?.title ?? album.tracks.first?.game ?? album.name
                }
                ForEach(grouped.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.filter(matches), id: \.self) { name in
                    groupButton(name, icon: "gamecontroller", albums: grouped[name] ?? [])
                }
            case .tracks:
                ForEach(player.games) { album in
                    ForEach(album.tracks.filter { matches($0.title) || matches(album.name) }) { track in
                        Button {
                            entries.append(PlaylistEntry(albumID: album.id, trackID: track.id))
                        } label: {
                            HStack {
                                PlaylistTrackLabel(item: .init(track: track, albumID: album.id), player: player)
                                Image(systemName: "plus.circle").accessibilityHidden(true)
                            }
                        }
                        .accessibilityHint("Acrescenta uma ocorrência desta faixa.")
                        .accessibilityIdentifier("playlist-picker-track-\(track.sourceName)")
                    }
                }
            }
        }
        .navigationTitle("Adicionar músicas")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar na biblioteca")
        .safeAreaInset(edge: .bottom) {
            if !entries.isEmpty {
                Button {
                    add(entries)
                    dismiss()
                } label: {
                    Text("Adicionar (\(entries.count))").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .padding(12)
                .background(.bar)
                .accessibilityIdentifier("confirm-playlist-tracks")
            }
        }
    }

    private func groupButton(_ name: String, icon: String, albums: [PlayerViewModel.Game]) -> some View {
        Button {
            entries += albums.flatMap { album in album.tracks.map { PlaylistEntry(albumID: album.id, trackID: $0.id) } }
        } label: {
            HStack {
                Label(name, systemImage: icon)
                Spacer()
                Image(systemName: "plus.circle").accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityHint("Acrescenta todas as faixas.")
    }

    private func matches(_ title: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || title.localizedStandardContains(query)
    }
}
