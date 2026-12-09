import PlayerDomain
import SwiftUI

struct LibraryPage: View {
    private enum ImportOrigin: Hashable {
        case toolbar, emptyLibrary
    }

    let model: PlayerViewModel
    let library: LibraryViewModel
    @Bindable var navigation: AppNavigation
    @State private var presentedImportFeedback: LibraryImportFeedback?
    @State private var selectedImportDetails: LibraryImportFeedback?
    @State private var showingImporter = false
    @State private var importOrigin: ImportOrigin?
    @AccessibilityFocusState(for: .voiceOver) private var focusedImportOrigin: ImportOrigin?
    @State private var pendingRemoval: LibraryViewModel.Removal?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack(path: $navigation.libraryPath) {
            LibraryAlbumGrid(albums: library.isLoading ? [] : library.games, artwork: library.artwork) {
                statusBanner
                if library.isLoading {
                    EmptyView()
                } else if library.games.isEmpty {
                    emptyLibrary
                } else {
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
            .overlay {
                if library.isLoading {
                    LoadingIndicator("Carregando biblioteca")
                }
            }
            .onChange(of: library.importFeedback?.id, initial: true) { _, _ in
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                    presentedImportFeedback = library.importFeedback
                }
            }
            .navigationTitle("Biblioteca")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        openImporter(from: .toolbar)
                    } label: {
                        if library.isImporting {
                            ProgressView()
                                .accessibilityHidden(true)
                        } else {
                            Image(systemName: "plus")
                        }
                    }
                    .disabled(library.isImporting)
                    .accessibilityLabel("Importar")
                    .accessibilityValue(library.isImporting ? "Importando arquivos" : "")
                    .accessibilityIdentifier("import-tracks")
                    .accessibilityFocused($focusedImportOrigin, equals: .toolbar)
                }
            }
            .navigationDestination(for: AppNavigation.LibraryRoute.self) { route in
                switch route {
                case let .console(console):
                    LibraryConsolePage(console: console, library: library)
                case let .album(id):
                    if let game = library.games.first(where: { $0.id == id }) {
                        AlbumPage(model: model, library: library, game: game, navigation: navigation) { pendingRemoval = $0 }
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: LibraryImportTypes.supported,
            allowsMultipleSelection: true,
            onCompletion: { result in
                restoreImportFocus()
                Task { await library.importFiles(result) }
            },
            onCancellation: restoreImportFocus
        )
        .sheet(item: $selectedImportDetails) { feedback in
            NavigationStack {
                List(Array(feedback.issues.enumerated()), id: \.offset) { _, issue in
                    Text(issue)
                }
                .navigationTitle("Detalhes da importação")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Concluir") { selectedImportDetails = nil }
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
        .onChange(of: library.games.isEmpty) { _, isEmpty in
            if !isEmpty, canRestoreImportFocus, focusedImportOrigin == .emptyLibrary {
                focusedImportOrigin = .toolbar
            }
        }
    }

    @ViewBuilder
    private var statusBanner: some View {
        if let feedback = presentedImportFeedback {
            OperationStatusIndicator(
                message: feedback.message,
                showDetails: feedback.issues.isEmpty ? nil : { selectedImportDetails = feedback },
                dismiss: {
                    if library.importFeedback?.id == feedback.id {
                        library.importFeedback = nil
                    }
                }
            )
            .id(feedback.id)
            .transition(.opacity)
        }
    }

    private var emptyLibrary: some View {
        ContentUnavailableView {
            Label("Biblioteca vazia", systemImage: "music.note")
        } description: {
            Text("Importe um SPC ou um álbum ZIP pelo app Arquivos.")
        } actions: {
            Button("Importar arquivos") { openImporter(from: .emptyLibrary) }
                .accessibilityFocused($focusedImportOrigin, equals: .emptyLibrary)
                .buttonStyle(PrimaryActionButtonStyle())
                .disabled(library.isImporting)
        }
    }

    private func openImporter(from origin: ImportOrigin) {
        importOrigin = origin
        focusedImportOrigin = nil
        showingImporter = true
    }

    private func restoreImportFocus() {
        guard let origin = importOrigin else { return }
        importOrigin = nil
        Task { @MainActor in
            await Task.yield()
            guard canRestoreImportFocus else { return }
            if origin == .emptyLibrary, !library.isLoading, library.games.isEmpty {
                focusedImportOrigin = .emptyLibrary
            } else {
                focusedImportOrigin = .toolbar
            }
        }
    }

    private var canRestoreImportFocus: Bool {
        navigation.selection == .library && navigation.libraryPath.isEmpty && !showingImporter
            && selectedImportDetails == nil && pendingRemoval == nil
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
