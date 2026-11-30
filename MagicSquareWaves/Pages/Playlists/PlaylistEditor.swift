import PhotosUI
import PlayerDomain
import SwiftUI

struct PlaylistEditor: View {
    let acceptRelationship: (String, String, String) async throws -> Void
    let player: PlayerViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: PlaylistEditorModel
    @State private var showingAI = false
    @State private var ai: AIPlaylistModel

    init(playlist: SavedPlaylist, player: PlayerViewModel, generator: PlaylistGenerator,
         acceptRelationship: @escaping (String, String, String) async throws -> Void,
         save: @escaping (SavedPlaylist) async throws -> Void) {
        _model = State(initialValue: PlaylistEditorModel(playlist: playlist, save: save))
        self.player = player
        self.acceptRelationship = acceptRelationship
        _ai = State(initialValue: AIPlaylistModel(generator: generator))
    }

    var body: some View {
        @Bindable var model = model
        let artwork = model.draft.artwork
        List {
            Section {
                HStack(spacing: 16) {
                    PhotosPicker(selection: $model.photo, matching: .images) {
                        PlaylistCover(data: artwork)
                            .frame(width: 72, height: 72)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "camera.fill").font(AppFont.caption)
                                    .padding(5).background(.regularMaterial, in: Circle())
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Escolher capa da galeria")
                    .disabled(model.isLoadingPhoto)
                    TextField("Título da playlist", text: $model.draft.title)
                        .accessibilityIdentifier("playlist-title")
                }
                if model.draft.artwork != nil {
                    Button("Remover capa", role: .destructive) { model.draft.artwork = nil }
                }
                if model.isLoadingPhoto { LoadingIndicator("Carregando capa") }
            }
            Section {
                NavigationLink {
                    PlaylistPicker(player: player) { entries in model.draft.entries += entries }
                } label: {
                    Label("Adicionar músicas", systemImage: "plus.circle")
                }
                let rows = player.playlistTracks(model.draft)
                let byID = Dictionary(uniqueKeysWithValues: rows.compactMap { row in row.id.map { ($0, row) } })
                ForEach(model.draft.entries) { entry in
                    if let item = byID[entry.id] {
                        PlaylistTrackLabel(item: item, player: player)
                            .accessibilityIdentifier("playlist-edit-entry-\(entry.id)")
                    } else {
                        Label("Faixa indisponível", systemImage: "music.note").foregroundStyle(AppColor.secondaryText)
                    }
                }
                .onDelete { model.draft.entries.remove(atOffsets: $0) }
                .onMove { model.draft.entries.move(fromOffsets: $0, toOffset: $1) }
            }
            if let review = model.review {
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
                    if model.cancelReview() {
                        showingAI = true
                    } else {
                        dismiss()
                    }
                }
                .disabled(model.isSaving)
            }
            ToolbarItemGroup(placement: .confirmationAction) {
                if model.draft.entries.count > 1 { EditButton().disabled(model.isSaving) }
                Button("Salvar") { Task { if await model.saveDraft() { dismiss() } } }
                    .disabled(!model.canSave)
                    .accessibilityIdentifier("save-playlist")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if model.canGenerate && model.review == nil {
                PrimaryActionFooter {
                    model.beginGeneration()
                    showingAI = true
                } label: {
                    Label("Criar com IA", systemImage: "sparkles")
                }
                .disabled(model.isSaving)
                .accessibilityIdentifier("create-ai-playlist")
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { model.refreshAvailability(ai.isAvailable) }
        }
        .fullScreenCover(isPresented: $showingAI) {
            NavigationStack {
                AIPlaylistView(player: player, model: ai, acceptRelationship: acceptRelationship, use: model.apply)
            }
            .tint(AppColor.accent)
        }
        .task(id: model.photo) { await model.loadPhoto(model.photo) }
        .alert("Playlist indisponível", isPresented: Binding(
            get: { model.error != nil }, set: { if !$0 { model.error = nil } }
        )) {} message: {
            Text(model.error ?? "")
        }
    }
}
