import Foundation
import Observation
import PhotosUI
import PlayerDomain
import SwiftUI

@MainActor @Observable
final class PlaylistEditorModel {
    var draft: SavedPlaylist
    var photo: PhotosPickerItem?
    private(set) var isSaving = false
    private(set) var isLoadingPhoto = false
    private(set) var review: PlaylistReview?
    private(set) var canGenerate = false
    var error: String?
    private var beforeGeneration: SavedPlaylist?
    private let save: (SavedPlaylist) async throws -> Void

    init(playlist: SavedPlaylist, save: @escaping (SavedPlaylist) async throws -> Void) {
        draft = playlist
        self.save = save
    }

    var canSave: Bool {
        !isSaving && !isLoadingPhoto && !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func refreshAvailability(_ available: Bool) { canGenerate = available }
    func beginGeneration() { beforeGeneration = draft }

    func apply(_ result: PlaylistReview) {
        draft.entries += result.entries
        if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft.title = result.title }
        review = result
    }

    func cancelReview() -> Bool {
        guard review != nil, let original = beforeGeneration else { return false }
        draft = original
        review = nil
        return true
    }

    func saveDraft() async -> Bool {
        guard canSave else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
            try await save(draft)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { isLoadingPhoto = false; return }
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
