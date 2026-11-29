import PlayerAudio
import PlayerCatalog
import PlayerStorage
import SwiftUI

@main
struct MagicSquareWavesApp: App {
    @State private var model: PlayerViewModel
    @State private var catalog: CatalogClient

    init() {
        let library = LibraryStore()
        _model = State(initialValue: PlayerViewModel(library: library, audio: AudioPlayback()))
        _catalog = State(initialValue: CatalogClient(library: library))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(model: model, catalog: catalog)
                .preferredColorScheme(.dark)
        }
    }
}
