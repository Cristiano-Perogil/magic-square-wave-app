import Observation
import PlayerDomain

@MainActor @Observable
final class AIPlaylistModel {
    private let generator: PlaylistGenerator
    var isAvailable: Bool { generator.isAvailable }

    init(generator: PlaylistGenerator) {
        self.generator = generator
    }

    var text = ""
    var continuation = PortalContinuation.resume
    var progress: PlaylistGenerator.Progress?
    var error: String?
    var task: Task<Void, Never>?

    func request(for games: [LibraryGame]) -> PlaylistRequest {
        PlaylistRequest(text: text, installed: games)
    }

    func start(
        request: PlaylistRequest,
        completion: @escaping (PlaylistReview) -> Void
    ) {
        guard task == nil else { return }
        error = nil
        progress = .research
        let route = request.continuation ?? continuation
        task = Task { [weak self] in
            guard let self else { return }
            defer { progress = nil; task = nil }
            do {
                let result = try await generator.generate(request, continuation: route) { self.progress = $0 }
                try Task.checkCancellation()
                completion(result)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    func cancel() { task?.cancel() }
}
