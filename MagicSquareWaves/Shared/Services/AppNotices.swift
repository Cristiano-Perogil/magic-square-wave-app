import Foundation
import Observation

@MainActor @Observable
final class AppNotices {
    struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        var issues: [String] = []
    }

    var current: Notice?
    var alert: Notice?

    func show(_ title: String, _ message: String) {
        current = Notice(title: title, message: message)
    }

    func showTitleNormalizationFailure(for album: String) {
        alert = Notice(title: "Não foi possível normalizar os nomes",
                       message: "“\(album)” está na biblioteca. As faixas sem correspondência mantiveram seus nomes.")
    }
}
