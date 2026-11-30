import PlayerDomain
import SwiftUI

struct PlaylistPicker: View {
    let player: PlayerViewModel
    let add: ([PlaylistEntry]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var model = PlaylistPickerModel()

    var body: some View {
        @Bindable var model = model
        List {
            Section {
                Picker("Mostrar", selection: $model.filter) {
                    ForEach(PlaylistPickerModel.Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            switch model.filter {
            case .albums:
                ForEach(model.albums(in: player.games)) { album in
                    groupButton(album.name, icon: "square.stack", albums: [album])
                }
            case .games:
                ForEach(model.groups(in: player.games)) { group in
                    groupButton(group.name, icon: "gamecontroller", albums: group.albums)
                }
            case .tracks:
                ForEach(player.games) { album in
                    ForEach(model.tracks(in: album)) { track in
                        Button {
                            model.select(track, in: album)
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
        .searchable(text: $model.search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar na biblioteca")
        .safeAreaInset(edge: .bottom) {
            if !model.entries.isEmpty {
                PrimaryActionFooter {
                    add(model.entries)
                    dismiss()
                } label: {
                    Text("Adicionar (\(model.entries.count))")
                }
                .accessibilityIdentifier("confirm-playlist-tracks")
            }
        }
    }

    private func groupButton(_ name: String, icon: String, albums: [LibraryGame]) -> some View {
        Button {
            model.select(albums)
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
}
